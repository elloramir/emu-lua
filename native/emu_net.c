// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// TCP connections, which never wait. To find the address of a host does wait, so only the worker
// threads ask for it (jobs/tasks/host.lua). What Windows does in another way is at the end.
// References: https://man7.org/linux/man-pages/man2/connect.2.html (EINPROGRESS) and
// https://man7.org/linux/man-pages/man3/getaddrinfo.3.html

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/socket.h>
#endif

#ifndef MSG_NOSIGNAL
#define MSG_NOSIGNAL 0 // there is no such signal, or emu_run turned it off
#endif

struct emu_socket {
    int handle;
    int state; // 0 while it connects, 1 connected, -1 it could not
};

static void start_net(void);
static int last_problem(void);
static const char *text_of(int problem);
static bool has_to_wait(int problem);
static bool never_wait(int handle);
static bool has_an_end(int handle); // the attempt to connect
static void close_handle(int handle);

// Only IPv4, as the servers of these movies.
int emu_resolve(const char *host, char *address, size_t size) {
    struct addrinfo hints = { .ai_family = AF_INET, .ai_socktype = SOCK_STREAM };
    struct addrinfo *found = NULL;
    start_net();
    int problem = getaddrinfo(host, NULL, &hints, &found);
    if (problem != 0) {
        fail("%s", gai_strerror(problem));
        return 0;
    }
    struct sockaddr_in *first = (struct sockaddr_in *)found->ai_addr;
    int is_written = inet_ntop(AF_INET, &first->sin_addr, address, (socklen_t)size) != NULL;
    freeaddrinfo(found);
    return is_written;
}

emu_socket *emu_socket_new(const char *address, int port) {
    struct sockaddr_in to = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
    if (inet_pton(AF_INET, address, &to.sin_addr) != 1) {
        fail("not an address: %s", address);
        return NULL;
    }
    start_net();
    int handle = (int)socket(AF_INET, SOCK_STREAM, 0);
    if (handle < 0 || !never_wait(handle)) {
        fail("%s", text_of(last_problem()));
        return NULL;
    }
    int yes = 1;
    setsockopt(handle, IPPROTO_TCP, TCP_NODELAY, (const void *)&yes, sizeof yes);

    emu_socket *made = calloc(1, sizeof *made);
    made->handle = handle;
    if (connect(handle, (struct sockaddr *)&to, sizeof to) == 0) {
        made->state = 1;
    } else if (!has_to_wait(last_problem())) {
        fail("%s", text_of(last_problem()));
        made->state = -1;
    }
    return made;
}

int emu_socket_state(emu_socket *socket) {
    if (socket->state != 0) {
        return socket->state;
    }
    if (!has_an_end(socket->handle)) {
        return 0;
    }
    int problem = 0;
    socklen_t size = sizeof problem;
    getsockopt(socket->handle, SOL_SOCKET, SO_ERROR, (void *)&problem, &size);
    if (problem) {
        fail("%s", text_of(problem));
    }
    socket->state = problem ? -1 : 1;
    return socket->state;
}

int emu_socket_send(emu_socket *socket, const void *bytes, size_t size) {
    int sent = (int)send(socket->handle, bytes, size, MSG_NOSIGNAL);
    if (sent >= 0) {
        return sent;
    }
    return has_to_wait(last_problem()) ? 0 : -1;
}

int emu_socket_receive(emu_socket *socket, void *bytes, size_t size) {
    int count = (int)recv(socket->handle, bytes, size, 0);
    if (count > 0) {
        return count;
    }
    // a count of 0 is the other side closing the connection, and is no problem to ask about
    return count < 0 && has_to_wait(last_problem()) ? 0 : -1;
}

void emu_socket_free(emu_socket *socket) {
    close_handle(socket->handle);
    free(socket);
}

#ifdef _WIN32

// Winsock is the same, but has to be started, and has its own errors.
// https://learn.microsoft.com/en-us/windows/win32/winsock/porting-socket-applications-to-winsock-2
static void start_winsock(void) {
    WSADATA about;
    WSAStartup(MAKEWORD(2, 2), &about);
}

static void start_net(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, start_winsock);
}

static int last_problem(void) {
    return WSAGetLastError();
}

static const char *text_of(int problem) {
    static _Thread_local char text[256];
    DWORD length = FormatMessageA(FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS, NULL,
        (DWORD)problem, 0, text, sizeof text, NULL);
    while (length > 0 && isspace((unsigned char)text[length - 1])) {
        length--; // it ends the line
    }
    text[length] = 0;
    return text;
}

static bool has_to_wait(int problem) {
    return problem == WSAEWOULDBLOCK;
}

static bool never_wait(int handle) {
    u_long yes = 1;
    return ioctlsocket((SOCKET)handle, FIONBIO, &yes) == 0;
}

// A connection that failed is among the exceptions, and one that was made can be written.
static bool has_an_end(int handle) {
    fd_set made, failed;
    FD_ZERO(&made);
    FD_ZERO(&failed);
    FD_SET((SOCKET)handle, &made);
    FD_SET((SOCKET)handle, &failed);
    struct timeval no_time = { 0, 0 };
    return select(0, NULL, &made, &failed, &no_time) > 0;
}

static void close_handle(int handle) {
    closesocket((SOCKET)handle);
}

#else

static void start_net(void) {
}

static int last_problem(void) {
    return errno;
}

static const char *text_of(int problem) {
    return strerror(problem);
}

// EINPROGRESS is of a connection that is still being made.
static bool has_to_wait(int problem) {
    return problem == EAGAIN || problem == EWOULDBLOCK || problem == EINTR
        || problem == EINPROGRESS;
}

// And does not go to the programs that this one starts.
static bool never_wait(int handle) {
    return fcntl(handle, F_SETFD, FD_CLOEXEC) == 0
        && fcntl(handle, F_SETFL, fcntl(handle, F_GETFL) | O_NONBLOCK) == 0;
}

// A socket gets writable when the attempt ends, well or not.
static bool has_an_end(int handle) {
    struct pollfd wanted = { .fd = handle, .events = POLLOUT };
    return poll(&wanted, 1, 0) > 0;
}

static void close_handle(int handle) {
    close(handle);
}

#endif

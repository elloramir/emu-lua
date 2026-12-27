// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// What Linux and macOS do alike, and Windows does not.
// Reference: https://pubs.opengroup.org/onlinepubs/9699919799/

#include <sys/wait.h>

#ifdef __APPLE__
#define OPENER "open"
#else
#define OPENER "xdg-open"
#endif

int emu_core_count(void) {
    long count = sysconf(_SC_NPROCESSORS_ONLN);
    return count > 0 ? (int)count : 1;
}

// With no shell: the address can have anything in it. The child has a child of its own, which
// nobody has to wait for.
int emu_open_url(const char *address) {
    pid_t child = fork();
    if (child < 0) {
        return 0;
    }
    if (child == 0) {
        if (fork() == 0) {
            setsid();
            execlp(OPENER, OPENER, address, (char *)NULL);
        }
        _exit(0);
    }
    waitpid(child, NULL, 0);
    return 1;
}

const char *emu_working_directory(void) {
    static char path[PATH_SIZE];
    return getcwd(path, sizeof path) ? path : ".";
}

void emu_start_again(const char *argument) {
    const char *program_path = emu_executable();
    char *arguments[] = { (char *)program_path, (char *)argument, NULL };
    execv(program_path, arguments);
    perror("could not start again");
}

static void make_one_folder(const char *path) {
    mkdir(path, 0755);
}

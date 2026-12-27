// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// The clock and the files, over the part of POSIX that Windows has too. What each system does in
// its own way is in emu_posix.c and emu_windows.c.
// Reference: https://pubs.opengroup.org/onlinepubs/9699919799/

#include <sys/stat.h>
#include <sys/time.h>

#define PATH_SIZE 4096

struct emu_folder {
    DIR *dir;
};

static _Thread_local char last_error[1024];

static void make_one_folder(const char *path); // emu_posix.c, emu_windows.c

// Keeps why something failed, for emu_error.
static void fail(const char *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    vsnprintf(last_error, sizeof last_error, format, arguments);
    va_end(arguments);
}

const char *emu_error(void) {
    return last_error;
}

// Whether nobody sees the window: the tests ask for it, and then no sound is heard either.
static bool is_headless(void) {
    const char *asked = getenv("EMU_HEADLESS");
    return asked && *asked && strcmp(asked, "0") != 0;
}

double emu_time(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (double)now.tv_sec + (double)now.tv_nsec * 1e-9;
}

double emu_wall_time(void) {
    struct timeval now;
    gettimeofday(&now, NULL);
    return (double)now.tv_sec + (double)now.tv_usec * 1e-6;
}

void emu_sleep(double seconds) {
    if (seconds <= 0) {
        return;
    }
    struct timespec left = { (time_t)seconds, 0 };
    left.tv_nsec = (long)((seconds - (double)left.tv_sec) * 1e9);
    while (nanosleep(&left, &left) != 0 && errno == EINTR) {
        // a signal woke it up: `left` has the time still to sleep
    }
}

emu_file_info emu_file_info_of(const char *path) {
    emu_file_info info = { 0, 0, 0 };
    struct stat found;
    if (stat(path, &found) != 0) {
        return info;
    }
    if (S_ISREG(found.st_mode)) {
        info.kind = 'f';
    } else if (S_ISDIR(found.st_mode)) {
        info.kind = 'd';
    }
    info.size = (double)found.st_size;
    info.modified = (double)found.st_mtime;
    return info;
}

// Makes the folders above it too.
int emu_make_folder(const char *path) {
    char part[PATH_SIZE];
    size_t length = strlen(path);
    if (length == 0 || length >= sizeof part) {
        return 0;
    }
    memcpy(part, path, length + 1);

    // cuts the path at each / in turn. Making one fails for the folders that are there already, so
    // only the end result is looked at
    for (size_t i = 1; i < length; i++) {
        if (part[i] == '/') {
            part[i] = 0;
            make_one_folder(part);
            part[i] = '/';
        }
    }
    make_one_folder(part);
    return emu_file_info_of(path).kind == 'd';
}

int emu_remove(const char *path) {
    return remove(path) == 0;
}

emu_folder *emu_folder_open(const char *path) {
    DIR *dir = opendir(path);
    if (!dir) {
        return NULL;
    }
    emu_folder *folder = malloc(sizeof *folder);
    folder->dir = dir;
    return folder;
}

const char *emu_folder_next(emu_folder *folder) {
    struct dirent *entry = readdir(folder->dir);
    while (entry && (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, ".."))) {
        entry = readdir(folder->dir);
    }
    return entry ? entry->d_name : NULL;
}

void emu_folder_close(emu_folder *folder) {
    closedir(folder->dir);
    free(folder);
}

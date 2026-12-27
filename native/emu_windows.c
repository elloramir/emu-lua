// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// What is only of Windows: its side of the machine, of the files and of the window. The keyboard is
// in emu_keys.c. Paths go in UTF-8, which emulua.rc asks of the system, and with / between folders.
// Reference: https://learn.microsoft.com/en-us/windows/win32/api/

#include <direct.h>

static void use_slashes(char *path);

int emu_core_count(void) {
    SYSTEM_INFO info;
    GetSystemInfo(&info);
    return (int)info.dwNumberOfProcessors;
}

// The answer of ShellExecute is an error up to 32.
int emu_open_url(const char *address) {
    return (INT_PTR)ShellExecuteA(NULL, "open", address, NULL, NULL, SW_SHOWNORMAL) > 32;
}

const char *emu_working_directory(void) {
    static char path[PATH_SIZE];
    if (!_getcwd(path, sizeof path)) {
        return ".";
    }
    use_slashes(path);
    return path;
}

const char *emu_executable(void) {
    static char path[PATH_SIZE];
    GetModuleFileNameA(NULL, path, sizeof path - 1);
    use_slashes(path);
    return path;
}

// Windows can not put another program in the place of this one, so the new one starts beside it.
// An address never has quotes: in one of the net they are %22, and a name of a file can not have
// them.
void emu_start_again(const char *argument) {
    char line[2 * PATH_SIZE];
    if (strchr(argument, '"')) {
        return;
    }
    snprintf(line, sizeof line, "\"%s\" \"%s\"", emu_executable(), argument);
    STARTUPINFOA start = { .cb = sizeof start };
    PROCESS_INFORMATION made;
    if (!CreateProcessA(NULL, line, NULL, NULL, FALSE, 0, NULL, NULL, &start, &made)) {
        fprintf(stderr, "could not start again: error %lu\n", GetLastError());
        return;
    }
    CloseHandle(made.hThread);
    CloseHandle(made.hProcess);
}

static void make_one_folder(const char *path) {
    _mkdir(path);
}

static void desktop_size(int *width, int *height) {
    *width = GetSystemMetrics(SM_CXSCREEN);
    *height = GetSystemMetrics(SM_CYSCREEN);
}

static void maximize_window(void) {
    ShowWindow((HWND)sapp_win32_get_hwnd(), SW_MAXIMIZE);
}

// The function is an extension, that not every card has.
// https://registry.khronos.org/OpenGL/extensions/EXT/WGL_EXT_swap_control.txt
static void set_vsync(bool is_on) {
    typedef BOOL (WINAPI *swap_interval)(int);
    swap_interval set = (swap_interval)(void *)wglGetProcAddress("wglSwapIntervalEXT");
    if (set) {
        set(is_on ? 1 : 0);
    }
}

static void use_slashes(char *path) {
    for (char *at = path; *at; at++) {
        if (*at == '\\') {
            *at = '/';
        }
    }
}

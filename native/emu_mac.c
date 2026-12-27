// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// What is only of macOS. The library is compiled there as Objective-C, for sokol_app and for this
// file: the rest of the system is in emu_posix.c, and the keyboard in emu_keys.c.
// Reference: https://developer.apple.com/documentation/appkit

#include <mach-o/dyld.h>

const char *emu_executable(void) {
    static char path[PATH_SIZE];
    char given[PATH_SIZE]; // it can go through links, or have ./ in it
    uint32_t size = sizeof given;
    if (_NSGetExecutablePath(given, &size) != 0 || !realpath(given, path)) {
        path[0] = 0;
    }
    return path;
}

static void desktop_size(int *width, int *height) {
    NSSize size = [NSScreen mainScreen].frame.size;
    *width = (int)size.width;
    *height = (int)size.height;
}

static void maximize_window(void) {
    NSWindow *window = (NSWindow *)sapp_macos_get_window();
    if (!window.zoomed) {
        [window zoom:nil];
    }
}

static void set_vsync(bool is_on) {
    GLint interval = is_on ? 1 : 0;
    [[NSOpenGLContext currentContext] setValues:&interval
                                   forParameter:NSOpenGLContextParameterSwapInterval];
}

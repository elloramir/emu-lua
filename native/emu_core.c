// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// The one file that is compiled to make emucore.so: it includes all the others, which share their
// static functions. What Lua sees of it is in emu_core.h.
//
// The third-party code comes first. What it exports stays inside: only the names that begin with
// emu_ are seen from outside the library (emu_core.map).
#define _GNU_SOURCE

#include "emu_core.h"

#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "emu_libs.c"

#include "emu_system.c"
#include "emu_bytes.c"
#include "emu_picture.c"
#include "emu_thread.c"
#include "emu_net.c"
#include "emu_audio.c"
#include "emu_gpu.c"
#include "emu_font.c"
#include "emu_window.c"
#include "emu_headless.c"

#ifdef _WIN32
#include "emu_windows.c"
#else
#include "emu_posix.c"
#endif
#ifdef __APPLE__
#include "emu_mac.c"
#endif
#ifdef __linux__
#include "emu_linux.c"
#else
#include "emu_keys.c"
#endif

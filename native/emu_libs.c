// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// The libraries of others, as they came: each has its license in its file or beside it.
//   sokol       window, drawing and sound   https://github.com/floooh/sokol
//   stb         pictures and letters        https://github.com/nothings/stb
//   dr_mp3      mp3                         https://github.com/mackron/dr_libs
//   libdeflate  zlib and deflate            https://github.com/ebiggers/libdeflate
//   lz4         lz4                         https://github.com/lz4/lz4

#ifdef __linux__
// Inside sokol_app, XMapWindow is our show_window (emu_linux.c): the window needs its class name
// before it appears, and sokol_app has no option for that.
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/Xatom.h>
#include <X11/keysym.h>
static int show_window(Display *display, Window window);
#define XMapWindow show_window
#define SOKOL_FORCE_EGL // the same way to OpenGL with a window and without one
#endif

#ifdef __APPLE__
// sokol_app asks for a card with acceleration. A virtual machine has none, and then macOS would
// give an old OpenGL instead of the one it has in software: this puts a harmless wish in that place.
#import <AppKit/AppKit.h>
#define NSOpenGLPFAAccelerated NSOpenGLPFAClosestPolicy
#endif

#ifdef _WIN32
#include <winsock2.h> // before windows.h, which sokol includes
#include <windows.h>
#include <mmsystem.h>
#include <shellapi.h>

// Windows only has OpenGL 1.1 ready to use. sokol_gfx finds the rest one by one, and these are the
// ones that emu_gpu.c needs and it does not.
#define SG_GL_FUNCS_EXT \
    _SG_XMACRO(glReadPixels, void, (GLint x, GLint y, GLsizei width, GLsizei height, \
        GLenum format, GLenum type, void *pixels)) \
    _SG_XMACRO(glMapBufferRange, void *, (GLenum target, GLintptr offset, GLsizeiptr length, \
        GLbitfield access)) \
    _SG_XMACRO(glUnmapBuffer, GLboolean, (GLenum target))
#define GL_PACK_ALIGNMENT 0x0D05
#define GL_DYNAMIC_DRAW 0x88E8
#define GL_MAX_SAMPLES 0x8D57
#define GL_MAP_WRITE_BIT 0x0002
#define GL_MAP_UNSYNCHRONIZED_BIT 0x0020
#endif

#define SOKOL_IMPL
#define SOKOL_NO_ENTRY
#define SOKOL_GLCORE
#include "libs/sokol/sokol_log.h"
#include "libs/sokol/sokol_app.h"
#include "libs/sokol/sokol_gfx.h"
#include "libs/sokol/sokol_audio.h"
#undef XMapWindow

#define STB_IMAGE_IMPLEMENTATION
#define STBI_NO_STDIO
#include "libs/stb/stb_image.h"
#define STB_IMAGE_WRITE_IMPLEMENTATION
#define STBI_WRITE_NO_STDIO
#include "libs/stb/stb_image_write.h"
#define STB_TRUETYPE_IMPLEMENTATION
#include "libs/stb/stb_truetype.h"

#define DR_MP3_IMPLEMENTATION
#define DR_MP3_NO_STDIO
#include "libs/dr_mp3.h"

#include "libs/lz4.c"

// lz4 and libdeflate, and the files of libdeflate among themselves, use the same names for macros
#undef likely
#undef unlikely
#undef MIN
#undef MAX
#include "libs/libdeflate/lib/utils.c"
#include "libs/libdeflate/lib/adler32.c"
#include "libs/libdeflate/lib/deflate_decompress.c"
#undef BITBUF_NBITS
#include "libs/libdeflate/lib/deflate_compress.c"
#include "libs/libdeflate/lib/zlib_decompress.c"
#include "libs/libdeflate/lib/zlib_compress.c"
#include "libs/libdeflate/lib/x86/cpu_features.c"
#include "libs/libdeflate/lib/arm/cpu_features.c"

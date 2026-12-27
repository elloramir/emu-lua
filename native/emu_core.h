// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// Everything emucore.so offers to Lua. platform/native.lua gives this same file to ffi.cdef,
// except for the lines that start with #, so it has only plain declarations and no macros.
//
// What a "new" function returns is released with the matching "free". Channels, shaders and fonts
// have none: they stay until the program ends. When a "new" function fails it returns NULL, and
// emu_error() says why.
// Reference: https://luajit.org/ext_ffi_api.html
#pragma once
#include <stddef.h>
#include <stdint.h>

// Why the last call of this thread failed.
const char *emu_error(void);

// The clock and the machine (emu_system.c).

double emu_time(void);      // seconds since some fixed moment: only good for differences
double emu_wall_time(void); // seconds since 1970
void emu_sleep(double seconds);
int emu_core_count(void);
int emu_open_url(const char *address);
const char *emu_working_directory(void);
const char *emu_executable(void); // the path of the program

// Another run of the program, with `argument` in the command line, for when this one ends. On Linux
// and macOS it takes the place of this one, and the function only returns when it can not.
void emu_start_again(const char *argument);

// Files (emu_system.c). `kind` is 'f' for a file, 'd' for a folder, 0 for none.

typedef struct emu_file_info {
    int kind;
    double size;     // bytes
    double modified; // seconds since 1970
} emu_file_info;

typedef struct emu_folder emu_folder;

emu_file_info emu_file_info_of(const char *path);
int emu_make_folder(const char *path);
int emu_remove(const char *path);
emu_folder *emu_folder_open(const char *path);
const char *emu_folder_next(emu_folder *folder); // a name, NULL at the end
void emu_folder_close(emu_folder *folder);

// Memory that threads can hand to each other (emu_bytes.c). It goes away with its last owner.

typedef struct emu_block {
    uint8_t *bytes;
    size_t size;
    int owners;
} emu_block;

emu_block *emu_block_new(size_t size);
void emu_block_keep(emu_block *block);
void emu_block_free(emu_block *block);

// Compression (emu_bytes.c). `format` is 'z' for zlib, 'd' for deflate and 'l' for lz4. `expected`
// is the size of what comes out when it is known, or 0.

emu_block *emu_compress(int format, const void *bytes, size_t size);
emu_block *emu_decompress(int format, const void *bytes, size_t size, size_t expected);

void emu_md5(const void *bytes, size_t size, uint8_t *digest);  // 16 bytes
void emu_sha1(const void *bytes, size_t size, uint8_t *digest); // 20 bytes

// Pictures in memory, 4 bytes a pixel, straight alpha (emu_picture.c).

emu_block *emu_picture_decode(const void *bytes, size_t size, int *width, int *height);
emu_block *emu_picture_encode_png(const void *pixels, int width, int height);

// Channels between threads (emu_thread.c): messages are bytes, and the first in is the first out.

typedef struct emu_channel emu_channel;

emu_channel *emu_channel_new(void);
void emu_channel_push(emu_channel *channel, const void *bytes, size_t size);
emu_block *emu_channel_pop(emu_channel *channel);  // NULL when it is empty
emu_block *emu_channel_wait(emu_channel *channel); // waits for one
void emu_channel_clear(emu_channel *channel);

// TCP that never blocks, except in emu_resolve (emu_net.c).

typedef struct emu_socket emu_socket;

int emu_resolve(const char *host, char *address, size_t size); // 0 when it fails
emu_socket *emu_socket_new(const char *address, int port);
int emu_socket_state(emu_socket *socket); // 0 while it connects, 1 connected, -1 it could not
// Sending and receiving answer how many bytes went through, 0 when it has to be tried later, and
// -1 when the connection is closed or lost.
int emu_socket_send(emu_socket *socket, const void *bytes, size_t size);
int emu_socket_receive(emu_socket *socket, void *bytes, size_t size);
void emu_socket_free(emu_socket *socket);

// Sounds and the ones being heard (emu_audio.c).

typedef struct emu_sound emu_sound;
typedef struct emu_voice emu_voice;

emu_sound *emu_sound_new(const void *samples, size_t size, int rate, int bits, int channels);
emu_sound *emu_sound_decode_mp3(const void *bytes, size_t size);
double emu_sound_duration(const emu_sound *sound); // seconds
void emu_sound_free(emu_sound *sound);

emu_voice *emu_voice_new(emu_sound *sound);
void emu_voice_play(emu_voice *voice);
int emu_voice_is_playing(emu_voice *voice);
void emu_voice_seek(emu_voice *voice, double seconds);
double emu_voice_tell(emu_voice *voice);
void emu_voice_set_volume(emu_voice *voice, float volume);
void emu_voice_free(emu_voice *voice);

// The window and the loop of the program (emu_window.c, and emu_headless.c for the one nobody
// sees).

typedef struct emu_program {
    const char *title;
    int width, height;
    void (*start)(void); // the window is there
    void (*frame)(void);
    void (*stop)(void);
} emu_program;

enum {
    EMU_EVENT_NONE,
    EMU_EVENT_MOUSE_MOVE,
    EMU_EVENT_MOUSE_DOWN,
    EMU_EVENT_MOUSE_UP,
    EMU_EVENT_WHEEL,
    EMU_EVENT_KEY_DOWN,
    EMU_EVENT_KEY_UP,
    EMU_EVENT_TEXT,
    EMU_EVENT_DROP
};

typedef struct emu_event {
    int kind;
    float x, y;    // of the mouse, or how much the wheel turned
    int button;    // 1 left, 2 right, 3 middle
    int presses;   // how many times in a row the button was clicked
    char text[64]; // name of the key, or what was typed
} emu_event;

enum { EMU_CURSOR_ARROW, EMU_CURSOR_HAND, EMU_CURSOR_IBEAM };

void emu_run(const emu_program *program); // until emu_quit, a signal, or the window is closed
void emu_quit(void);
int emu_next_event(emu_event *event); // 0 when there is no other
const char *emu_dropped_file(void);

int emu_window_width(void);
int emu_window_height(void);
void emu_desktop_size(int *width, int *height);
void emu_window_maximize(void);
int emu_window_is_fullscreen(void);
void emu_window_set_fullscreen(int is_fullscreen);
void emu_window_set_vsync(int is_on);
void emu_window_set_icon(const uint8_t *file, size_t size); // an .ico
void emu_window_set_cursor(int cursor);
void emu_window_show_cursor(int is_shown);
void emu_set_clipboard(const char *text);
const char *emu_clipboard(void);

// Drawing (emu_gpu.c). An emu_state says how to draw, and every draw is given one: Lua changes its
// fields, and there is no other state to set. Colors go from 0 to 1.

typedef struct emu_texture emu_texture;
typedef struct emu_mesh emu_mesh;
typedef struct emu_shader emu_shader;
typedef struct emu_font emu_font;

enum {
    EMU_BLEND_ALPHA,
    EMU_BLEND_ADD,
    EMU_BLEND_SUBTRACT,
    EMU_BLEND_MULTIPLY,
    EMU_BLEND_SCREEN,
    EMU_BLEND_LIGHTEN,
    EMU_BLEND_DARKEN,
    EMU_BLEND_REPLACE
};

// With the last three nothing is painted: what is drawn changes the stencil where it is.
enum {
    EMU_STENCIL_OFF,
    EMU_STENCIL_EQUAL, // only where the stencil is `level`
    EMU_STENCIL_REPLACE,
    EMU_STENCIL_INCREMENT,
    EMU_STENCIL_DECREMENT
};

typedef struct emu_state {
    double a, b, c, d, tx, ty; // x' = a x + c y + tx, y' = b x + d y + ty
    float color[4];
    int blend;
    int is_straight; // the colors drawn are not multiplied by their alpha yet
    int stencil, level;
    int has_scissor, left, top, width, height; // pixels of the target
    emu_texture *canvas;  // NULL for the window
    int layer;            // of the canvas, from 0
    int has_stencil;      // borrow a stencil for the canvas, cleared to 0
    emu_texture *stencil_canvas; // or use this one, with what it already holds
    emu_shader *shader;   // NULL for the plain one
} emu_state;

int emu_max_samples(void);
void emu_target_size(const emu_state *state, int *width, int *height);
void emu_clear(const emu_state *state, float r, float g, float b, float a);
void emu_clear_stencil(const emu_state *state);

// `kind` is 'c' for colors of a byte, 'f' for floats. The pixels can be NULL.
emu_texture *emu_texture_new(int kind, int width, int height, const void *pixels);
void emu_texture_write(emu_texture *texture, const void *pixels, int rows); // the first rows
// `layers` is 0 for one that is no array. `kind` is 'c', or 's' for a stencil.
emu_texture *emu_canvas_new(int kind, int width, int height, int layers, int samples);
void emu_canvas_read(emu_texture *canvas, void *pixels);
void emu_canvas_copy_layer(emu_texture *from, emu_texture *to, int layer);
// Copies to `to` a rectangle of what the canvas of `state` holds so far. Drawing on that canvas
// goes on after it, with no need to end and begin again.
void emu_canvas_grab(const emu_state *state, emu_texture *to, int x0, int y0, int x1, int y1);
void emu_window_read(void *pixels);
void emu_texture_set_smooth(emu_texture *texture, int is_smooth);
void emu_texture_free(emu_texture *texture);

// Triangles in the layout of the shader of the scene: see render/vertex.lua.
emu_mesh *emu_mesh_new(int vertex_count, int vertex_size);
// `size` and `offset` are bytes. A write at 0 forgets all that was there.
void emu_mesh_write(emu_mesh *mesh, const void *vertices, size_t size, size_t offset);
void emu_mesh_write_indices(emu_mesh *mesh, const void *indices, size_t size, int is_wide);
void emu_mesh_free(emu_mesh *mesh);

// The code of a shader is GLSL 3.30 without the #version. A vertex shader reads the vertices and
// says where they go with what VERTEX_HEAD of emu_gpu.c gives it, and a pixel shader writes
// `outColor`. One with no vertex shader is for emu_draw_texture: it has the inputs vPlace and
// vColor, and the texture in `picture`.

// A uniform is `count` numbers of `width` floats (1, 2, 4 or 16). The ones of a group, from 1 to 7,
// come one after the other in the list and are sent together when any of them changes. `stage` is
// 'v' or 'p', the same in the whole group.
typedef struct emu_uniform {
    const char *name;
    int width, count, group, stage;
} emu_uniform;

// `kind` is '2' for a texture, 'a' for an array.
typedef struct emu_sampler {
    const char *name;
    int kind, stage;
} emu_sampler;

emu_shader *emu_shader_new(const char *vertex, const char *pixel,
    const emu_uniform *uniforms, int uniform_count, const emu_sampler *samplers, int sampler_count);
// Where to write the numbers of a uniform. After writing, call emu_shader_changed for its group.
float *emu_shader_values(emu_shader *shader, int uniform);
// `count` is how much of the first uniform of the group is in use, 0 for all.
void emu_shader_changed(emu_shader *shader, int group, int count);
void emu_shader_set_texture(emu_shader *shader, int sampler, emu_texture *texture);

// `first` and `count` are of indices. The state must have a shader: the plain one is for textures.
void emu_draw_mesh(const emu_state *state, emu_mesh *mesh, int first, int count);
// A rectangle with the part of a texture that goes from u0, v0 to u1, v1 (0 to 1).
void emu_draw_texture(const emu_state *state, emu_texture *texture, float x, float y,
    float width, float height, float u0, float v0, float u1, float v1);
void emu_draw_rectangle(const emu_state *state, float x, float y, float width, float height);

// `bytes` is a TrueType file, and `size` how many pixels its letters are.
emu_font *emu_font_new(const void *bytes, size_t length, float size);
int emu_font_height(const emu_font *font);
int emu_font_width(emu_font *font, const char *text, size_t length);
void emu_draw_text(const emu_state *state, emu_font *font, const char *text, size_t length,
    float x, float y);

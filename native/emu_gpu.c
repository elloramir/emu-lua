// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// Drawing, over sokol_gfx. A draw says all it needs in an emu_state, and what is here finds out
// what is not set yet: the pass of its canvas, the pipeline, the scissor, the uniforms and the
// textures.
//
// Rectangles, pictures and letters are put together in `quads` while they want the same state, and
// go to the card in one draw. Anything that reads what was drawn, or that draws something else,
// sends them first (flush_quads).
//
// Some things sokol_gfx can not do, and OpenGL is called for them directly: to change part of a
// buffer or of a texture more than once in a frame, to copy from the canvas that is being drawn to,
// and to read pixels. sokol_gfx remembers what it set in OpenGL (`_sg.gl.cache`), so the code that
// changes it here puts it back, or corrects what is remembered.
//
// The first row of a canvas is the top one, as in the textures. OpenGL has the first row of the
// window at the bottom, so what goes there is turned over.
// References: https://github.com/floooh/sokol/blob/master/sokol_gfx.h and
// https://registry.khronos.org/OpenGL-Refpages/gl4/

#define VERTEX_SIZE 24 // bytes, see render/vertex.lua
#define MAX_QUADS 1024 // in one draw
#define QUAD_VERTICES 6 // two triangles
#define RING_SIZE (2 * 1024 * 1024) // bytes
#define MAX_PIPELINES 1024 // a power of two
#define MAX_UNIFORMS 16
#define MAX_SAMPLERS 8
#define VIEW_FLOATS 12
#define MAX_LENT 32
#define LENT_FRAMES 60 // a stencil that nobody asked for this long goes away

typedef struct vertex {
    float x, y, u, v;
    uint16_t instance, paint;
    uint8_t color[4];
} vertex;

_Static_assert(sizeof(vertex) == VERTEX_SIZE, "the vertex is not the one of render/vertex.lua");

struct emu_texture {
    int kind; // 'c', 'f' or 's', as in emu_texture_new and emu_canvas_new
    int width, height;
    int layers; // 0 for one that is no array
    int samples;
    bool is_smooth;
    bool is_unset;     // nothing was drawn on `many` yet
    sg_image image;    // the pixels that are read; a stencil has none
    sg_image many;     // with samples, or a stencil: what is drawn on in the place of `image`
    sg_view view;      // to read `image`
    sg_view *targets;  // to draw on it, one a layer
    sg_view resolve;   // where the samples of `many` are put together: `image`
    GLuint *framebuffers; // of `image`, one a layer
    int frame; // when a lent stencil was last used
};

struct emu_mesh {
    sg_buffer vertices, indices;
    int index_size; // bytes of the buffer
    bool is_wide;
};

typedef struct uniform_group {
    bool is_used, has_changed;
    size_t start, size; // in floats
    int count;          // how much of its first uniform is in use, 0 for all
} uniform_group;

struct emu_shader {
    emu_shader *next;
    sg_shader id;
    int number;
    float *values;
    size_t starts[MAX_UNIFORMS]; // of each uniform, in `values`
    uniform_group groups[SG_MAX_UNIFORMBLOCK_BINDSLOTS]; // the first is of the view
    int sampler_count;
    int sampler_kinds[MAX_SAMPLERS];
    emu_texture *textures[MAX_SAMPLERS];
    bool is_picture;
    float view[VIEW_FLOATS]; // the last one it was sent
};

typedef struct pipeline_entry {
    uint32_t key; // 0 for a free place
    sg_pipeline id;
} pipeline_entry;

// What every vertex shader begins with.
static const char VERTEX_HEAD[] =
    "#version 330 core\n"
    "layout(location = 0) in vec2 aPlace;\n"
    "layout(location = 1) in vec2 aPaintCoord;\n"
    "layout(location = 2) in vec2 aRef;\n"
    "layout(location = 3) in vec4 aColor;\n"
    "uniform vec4 view[3];\n" // a, b, c, d; tx, ty; from pixels to -1..1: scale and offset
    "vec2 toPixels(vec2 p) {\n"
    "    return view[0].xy * p.x + view[0].zw * p.y + view[1].xy;\n"
    "}\n"
    "vec4 project(vec2 p) {\n"
    "    return vec4(toPixels(p) * view[2].xy + view[2].zw, 0.0, 1.0);\n"
    "}\n";

static const char PIXEL_HEAD[] =
    "#version 330 core\n"
    "layout(location = 0) out vec4 outColor;\n";

static const char PICTURE_VERTEX[] =
    "out vec2 vPlace;\n"
    "out vec4 vColor;\n"
    "void main() {\n"
    "    vPlace = aPaintCoord;\n"
    "    vColor = aColor;\n"
    "    gl_Position = project(aPlace);\n"
    "}\n";

static const char PICTURE_HEAD[] =
    "in vec2 vPlace;\n"
    "in vec4 vColor;\n"
    "uniform sampler2D picture;\n";

static const char PLAIN_PIXEL[] =
    "void main() {\n"
    "    outColor = texture(picture, vPlace) * vColor;\n"
    "}\n";

static struct {
    GLuint screen; // framebuffer in the place of the window
    int frame;
    sg_sampler smooth, sharp;
    emu_texture *white;
    emu_texture *empty_array; // for a sampler of arrays that was given none; the others get `white`
    emu_shader *plain;
    emu_shader *shaders;
    int shader_count;
    pipeline_entry pipelines[MAX_PIPELINES];
    emu_texture *lent[MAX_LENT];
} gpu;

// What is set in the pass that is open.
static struct {
    bool is_open;
    emu_texture *canvas;
    int layer;
    bool has_stencil;
    emu_texture *stencil_canvas;
    int width, height, samples;
    uint32_t pipeline; // its key, 0 for none
    int level;         // of the stencil, -1 when it is to be sent
    bool has_scissor;
    int left, top, scissor_width, scissor_height;
    emu_shader *shader; // of the bindings, NULL when they are to be sent
    uint32_t vertices, indices;
} pass;

static struct {
    emu_state state;
    emu_texture *texture;
    vertex list[MAX_QUADS * QUAD_VERTICES];
    int count; // vertices
    sg_buffer ring;
    int at; // bytes of the ring already used
} quads;

static sg_sampler new_sampler(sg_filter filter);
static emu_texture *new_texture(int kind, int width, int height, int layers, int samples);
static int layer_count(const emu_texture *texture);
static void make_canvas_views(emu_texture *canvas);
static void clear_new_canvas(emu_texture *canvas);
static GLuint gl_texture(const emu_texture *texture);
static void write_pixels(emu_texture *texture, const void *pixels, int rows);
static sg_buffer new_buffer(size_t size, bool has_indices);
static void write_buffer(sg_buffer buffer, const void *bytes, size_t size, size_t offset);
static void add_uniforms(emu_shader *shader, sg_shader_desc *wanted, const emu_uniform *uniforms,
    int count);
static sg_uniform_type uniform_type(int width);
static void add_sampler(emu_shader *shader, sg_shader_desc *wanted, const emu_sampler *sampler);
static void use_pass(const emu_state *state);
static void attach_canvas(sg_pass *wanted, const emu_state *state);
static void end_pass(void);
static emu_texture *lend_stencil(int width, int height, int samples);
static void free_lent_stencils(void);
static void open_masks(void);
static void bind_framebuffer(void);
static void prepare(const emu_state *state, emu_shader *shader, sg_index_type index_type,
    const float *matrix, uint32_t vertices, uint32_t indices);
static sg_pipeline pipeline_for(uint32_t key, const emu_state *state, emu_shader *shader,
    sg_index_type index_type);
static sg_pipeline make_pipeline(const emu_state *state, emu_shader *shader,
    sg_index_type index_type);
static sg_blend_state blend_of(const emu_state *state);
static sg_stencil_state stencil_of(int stencil);
static void send_scissor(const emu_state *state);
static void send_uniforms(emu_shader *shader, const float *matrix);
static void bind_all(emu_shader *shader, uint32_t vertices, uint32_t indices);
static void add_quad(const emu_state *state, emu_texture *texture, const float *box,
    const float *part);
static uint8_t to_byte(float value);
static bool wants_same(const emu_state *a, const emu_state *b);
static bool has_same_scissor(const emu_state *a, const emu_state *b);
static void flush_quads(void);

static void start_gpu(GLuint screen) {
    gpu.screen = screen;
    sg_setup(&(sg_desc){
        .buffer_pool_size = 60000,
        .image_pool_size = 20000,
        .view_pool_size = 40000,
        .pipeline_pool_size = MAX_PIPELINES,
        .shader_pool_size = 64,
        .environment.defaults = {
            .color_format = SG_PIXELFORMAT_RGBA8,
            .depth_format = SG_PIXELFORMAT_NONE,
            .sample_count = 1,
        },
        .logger.func = slog_func,
    });
    // a pass here draws on one color only: with a higher limit sokol_gfx would detach the others,
    // that are never there, at the start of each pass
    _sg.limits.max_color_attachments = 1;

    gpu.smooth = new_sampler(SG_FILTER_LINEAR);
    gpu.sharp = new_sampler(SG_FILTER_NEAREST);
    static const uint8_t WHITE[4] = { 255, 255, 255, 255 };
    gpu.white = emu_texture_new('c', 1, 1, WHITE);
    gpu.empty_array = emu_canvas_new('c', 1, 1, 1, 1);
    gpu.plain = emu_shader_new(NULL, PLAIN_PIXEL, NULL, 0, NULL, 0);
    if (!gpu.plain) {
        fprintf(stderr, "this machine has no OpenGL 3.3\n");
        exit(1);
    }
    quads.ring = new_buffer(RING_SIZE, false);
    quads.at = RING_SIZE; // so that the first use asks for its memory
}

static void stop_gpu(void) {
    sg_shutdown();
}

static void end_gpu_frame(void) {
    flush_quads();
    end_pass();
    sg_commit();
    gpu.frame++;
    free_lent_stencils();
}

int emu_max_samples(void) {
    static GLint samples = 0;
    if (samples == 0) {
        glGetIntegerv(GL_MAX_SAMPLES, &samples);
    }
    return samples;
}

void emu_target_size(const emu_state *state, int *width, int *height) {
    *width = state->canvas ? state->canvas->width : emu_window_width();
    *height = state->canvas ? state->canvas->height : emu_window_height();
}

// Only inside the scissor. The stencil is cleared too.
void emu_clear(const emu_state *state, float r, float g, float b, float a) {
    flush_quads();
    use_pass(state);
    send_scissor(state);
    open_masks();
    glClearBufferfv(GL_COLOR, 0, (float[4]){ r, g, b, a });
    if (state->has_stencil || state->stencil_canvas) {
        glClearBufferiv(GL_STENCIL, 0, &(GLint){ 0 });
    }
}

void emu_clear_stencil(const emu_state *state) {
    flush_quads();
    use_pass(state);
    send_scissor(state);
    open_masks();
    glClearBufferiv(GL_STENCIL, 0, &(GLint){ 0 });
}

emu_texture *emu_texture_new(int kind, int width, int height, const void *pixels) {
    emu_texture *texture = new_texture(kind, width, height, 0, 1);
    texture->is_smooth = kind != 'f';
    texture->image = sg_make_image(&(sg_image_desc){
        .width = width,
        .height = height,
        .pixel_format = kind == 'f' ? SG_PIXELFORMAT_RGBA32F : SG_PIXELFORMAT_RGBA8,
        .usage.write_unsealed = true,
    });
    sg_seal_image(texture->image);
    texture->view = sg_make_view(&(sg_view_desc){ .texture.image = texture->image });
    if (sg_query_view_state(texture->view) != SG_RESOURCESTATE_VALID) {
        emu_texture_free(texture);
        fail("could not make a texture of %d x %d", width, height);
        return NULL;
    }
    if (pixels) {
        write_pixels(texture, pixels, height);
    }
    return texture;
}

void emu_texture_write(emu_texture *texture, const void *pixels, int rows) {
    flush_quads();
    write_pixels(texture, pixels, rows);
}

emu_texture *emu_canvas_new(int kind, int width, int height, int layers, int samples) {
    emu_texture *canvas = new_texture(kind, width, height, layers, samples > 1 ? samples : 1);
    canvas->is_smooth = true;
    bool is_stencil = kind == 's';
    bool has_samples = canvas->samples > 1;
    sg_image_desc wanted = {
        .type = layers > 0 ? SG_IMAGETYPE_ARRAY : SG_IMAGETYPE_2D,
        .width = width,
        .height = height,
        .num_slices = layer_count(canvas),
        .pixel_format = is_stencil ? SG_PIXELFORMAT_DEPTH_STENCIL : SG_PIXELFORMAT_RGBA8,
    };

    // what is drawn on, when that is not the image that is read
    if (has_samples || is_stencil) {
        sg_image_desc many = wanted;
        many.sample_count = canvas->samples;
        many.usage.color_attachment = !is_stencil;
        many.usage.depth_stencil_attachment = is_stencil;
        canvas->many = sg_make_image(&many);
        canvas->is_unset = true;
    }

    // what is read: drawn on directly, or where the samples are put together
    if (!is_stencil) {
        wanted.usage.color_attachment = !has_samples;
        wanted.usage.resolve_attachment = has_samples;
        canvas->image = sg_make_image(&wanted);
        canvas->view = sg_make_view(&(sg_view_desc){ .texture.image = canvas->image });
    }

    make_canvas_views(canvas);
    if (sg_query_view_state(canvas->targets[0]) != SG_RESOURCESTATE_VALID) {
        emu_texture_free(canvas);
        fail("could not make a canvas of %d x %d", width, height);
        return NULL;
    }
    if (!is_stencil) {
        clear_new_canvas(canvas);
    }
    return canvas;
}

void emu_canvas_read(emu_texture *canvas, void *pixels) {
    flush_quads();
    end_pass(); // it puts the samples together
    glBindFramebuffer(GL_READ_FRAMEBUFFER, canvas->framebuffers[0]);
    glPixelStorei(GL_PACK_ALIGNMENT, 1);
    glReadPixels(0, 0, canvas->width, canvas->height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

void emu_canvas_copy_layer(emu_texture *from, emu_texture *to, int layer) {
    flush_quads();
    end_pass();
    glDisable(GL_SCISSOR_TEST);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, from->framebuffers[layer]);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, to->framebuffers[layer]);
    glBlitFramebuffer(0, 0, from->width, from->height, 0, 0, from->width, from->height,
        GL_COLOR_BUFFER_BIT, GL_NEAREST);
    glEnable(GL_SCISSOR_TEST);
}

// The pass stays open: to leave the canvas would put all of its samples together, each time.
void emu_canvas_grab(const emu_state *state, emu_texture *to, int x0, int y0, int x1, int y1) {
    flush_quads();
    use_pass(state);
    glDisable(GL_SCISSOR_TEST); // it would cut the copy
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, to->framebuffers[0]);
    glBlitFramebuffer(x0, y0, x1, y1, x0, y0, x1, y1, GL_COLOR_BUFFER_BIT, GL_NEAREST);
    glEnable(GL_SCISSOR_TEST);
    bind_framebuffer();
}

void emu_window_read(void *pixels) {
    flush_quads();
    end_pass();
    int width = emu_window_width(), height = emu_window_height();
    size_t stride = (size_t)width * 4;
    glBindFramebuffer(GL_READ_FRAMEBUFFER, gpu.screen);
    glPixelStorei(GL_PACK_ALIGNMENT, 1);
    glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);

    // the first row that comes is the bottom one
    uint8_t *rows = pixels;
    uint8_t *kept = malloc(stride);
    for (int y = 0; y < height / 2; y++) {
        uint8_t *upper = rows + (size_t)y * stride;
        uint8_t *lower = rows + (size_t)(height - 1 - y) * stride;
        memcpy(kept, upper, stride);
        memcpy(upper, lower, stride);
        memcpy(lower, kept, stride);
    }
    free(kept);

    // the window is opaque, whatever alpha the drawing left in it
    for (size_t i = 3; i < stride * (size_t)height; i += 4) {
        rows[i] = 255;
    }
}

void emu_texture_set_smooth(emu_texture *texture, int is_smooth) {
    bool wanted = is_smooth != 0;
    if (texture->is_smooth == wanted) {
        return;
    }
    flush_quads();
    texture->is_smooth = wanted;
    pass.shader = NULL; // the sampler goes with the bindings
}

void emu_texture_free(emu_texture *texture) {
    flush_quads();
    if (pass.is_open && (pass.canvas == texture || pass.stencil_canvas == texture)) {
        end_pass();
    }
    // no shader can be left with it
    for (emu_shader *shader = gpu.shaders; shader; shader = shader->next) {
        for (int i = 0; i < shader->sampler_count; i++) {
            if (shader->textures[i] == texture) {
                shader->textures[i] = NULL;
                pass.shader = NULL;
            }
        }
    }

    int layers = layer_count(texture);
    for (int i = 0; texture->targets && i < layers; i++) {
        sg_destroy_view(texture->targets[i]);
    }
    if (texture->framebuffers) {
        glDeleteFramebuffers(layers, texture->framebuffers);
    }
    sg_destroy_view(texture->resolve);
    sg_destroy_view(texture->view);
    sg_destroy_image(texture->many);
    sg_destroy_image(texture->image);
    free(texture->targets);
    free(texture->framebuffers);
    free(texture);
}

emu_mesh *emu_mesh_new(int vertex_count, int vertex_size) {
    emu_mesh *mesh = calloc(1, sizeof *mesh);
    mesh->vertices = new_buffer((size_t)vertex_count * (size_t)vertex_size, false);
    return mesh;
}

void emu_mesh_write(emu_mesh *mesh, const void *vertices, size_t size, size_t offset) {
    write_buffer(mesh->vertices, vertices, size, offset);
}

void emu_mesh_write_indices(emu_mesh *mesh, const void *indices, size_t size, int is_wide) {
    if ((size_t)mesh->index_size < size) {
        sg_destroy_buffer(mesh->indices);
        size_t room = size + size / 4;
        mesh->indices = new_buffer(room, true);
        mesh->index_size = (int)room;
    }
    mesh->is_wide = is_wide != 0;
    write_buffer(mesh->indices, indices, size, 0);
}

void emu_mesh_free(emu_mesh *mesh) {
    sg_destroy_buffer(mesh->vertices);
    sg_destroy_buffer(mesh->indices);
    pass.shader = NULL; // its buffers can be the ones that are bound
    free(mesh);
}

emu_shader *emu_shader_new(const char *vertex_code, const char *pixel_code,
    const emu_uniform *uniforms, int uniform_count, const emu_sampler *samplers,
    int sampler_count) {
    emu_shader *shader = calloc(1, sizeof *shader);
    shader->is_picture = vertex_code == NULL;

    const char *vertex_body = vertex_code ? vertex_code : PICTURE_VERTEX;
    const char *picture_head = shader->is_picture ? PICTURE_HEAD : "";
    char *vertex_source = NULL, *pixel_source = NULL;
    if (asprintf(&vertex_source, "%s%s", VERTEX_HEAD, vertex_body) < 0
        || asprintf(&pixel_source, "%s%s%s", PIXEL_HEAD, picture_head, pixel_code) < 0) {
        abort();
    }
    sg_shader_desc wanted = {
        .vertex_func.source = vertex_source,
        .fragment_func.source = pixel_source,
        .uniform_blocks[0] = {
            .stage = SG_SHADERSTAGE_VERTEX,
            .size = VIEW_FLOATS * sizeof(float),
            .glsl_uniforms[0] = { SG_UNIFORMTYPE_FLOAT4, VIEW_FLOATS / 4, "view" },
        },
    };
    add_uniforms(shader, &wanted, uniforms, uniform_count);

    // the texture of a picture is always the first
    if (shader->is_picture) {
        add_sampler(shader, &wanted, &(emu_sampler){ "picture", '2', 'p' });
    }
    for (int i = 0; i < sampler_count; i++) {
        add_sampler(shader, &wanted, &samplers[i]);
    }

    shader->id = sg_make_shader(&wanted);
    free(vertex_source);
    free(pixel_source);
    if (sg_query_shader_state(shader->id) != SG_RESOURCESTATE_VALID) {
        sg_destroy_shader(shader->id);
        free(shader->values);
        free(shader);
        fail("could not compile a shader: the reason was printed");
        return NULL;
    }
    shader->number = ++gpu.shader_count;
    shader->next = gpu.shaders;
    gpu.shaders = shader;
    return shader;
}

float *emu_shader_values(emu_shader *shader, int uniform) {
    return shader->values + shader->starts[uniform];
}

void emu_shader_changed(emu_shader *shader, int group, int count) {
    shader->groups[group].has_changed = true;
    shader->groups[group].count = count;
}

void emu_shader_set_texture(emu_shader *shader, int sampler, emu_texture *texture) {
    int slot = sampler + (shader->is_picture ? 1 : 0);
    if (shader->textures[slot] != texture) {
        shader->textures[slot] = texture;
        if (pass.shader == shader) {
            pass.shader = NULL;
        }
    }
}

void emu_draw_mesh(const emu_state *state, emu_mesh *mesh, int first, int count) {
    flush_quads();
    use_pass(state);
    float matrix[6] = {
        (float)state->a, (float)state->b, (float)state->c, (float)state->d,
        (float)state->tx, (float)state->ty,
    };
    sg_index_type type = mesh->is_wide ? SG_INDEXTYPE_UINT32 : SG_INDEXTYPE_UINT16;
    prepare(state, state->shader, type, matrix, mesh->vertices.id, mesh->indices.id);
    sg_draw(first, count, 1);
}

void emu_draw_texture(const emu_state *state, emu_texture *texture, float x, float y,
    float width, float height, float u0, float v0, float u1, float v1) {
    float box[4] = { x, y, x + width, y + height };
    float part[4] = { u0, v0, u1, v1 };
    add_quad(state, texture, box, part);
    if (state->shader) {
        flush_quads(); // its uniforms can change before the next one
    }
}

void emu_draw_rectangle(const emu_state *state, float x, float y, float width, float height) {
    float box[4] = { x, y, x + width, y + height };
    float part[4] = { 0, 0, 1, 1 };
    add_quad(state, gpu.white, box, part);
}

static sg_sampler new_sampler(sg_filter filter) {
    return sg_make_sampler(&(sg_sampler_desc){
        .min_filter = filter,
        .mag_filter = filter,
        .wrap_u = SG_WRAP_CLAMP_TO_EDGE,
        .wrap_v = SG_WRAP_CLAMP_TO_EDGE,
    });
}

static emu_texture *new_texture(int kind, int width, int height, int layers, int samples) {
    emu_texture *texture = calloc(1, sizeof *texture);
    texture->kind = kind;
    texture->width = width;
    texture->height = height;
    texture->layers = layers;
    texture->samples = samples;
    return texture;
}

// One that is no array still has a layer to draw on.
static int layer_count(const emu_texture *texture) {
    return texture->layers > 0 ? texture->layers : 1;
}

static void make_canvas_views(emu_texture *canvas) {
    bool is_stencil = canvas->kind == 's';
    int layers = layer_count(canvas);
    canvas->targets = calloc((size_t)layers, sizeof *canvas->targets);
    sg_image drawn = canvas->many.id ? canvas->many : canvas->image;
    for (int i = 0; i < layers; i++) {
        sg_image_view_desc part = { .image = drawn, .slice = i };
        canvas->targets[i] = is_stencil
            ? sg_make_view(&(sg_view_desc){ .depth_stencil_attachment = part })
            : sg_make_view(&(sg_view_desc){ .color_attachment = part });
    }
    if (canvas->many.id && !is_stencil) {
        canvas->resolve = sg_make_view(&(sg_view_desc){
            .resolve_attachment.image = canvas->image,
        });
    }
}

// Transparent, and with a framebuffer for what OpenGL is asked to do with it.
static void clear_new_canvas(emu_texture *canvas) {
    flush_quads();
    int layers = layer_count(canvas);
    canvas->framebuffers = calloc((size_t)layers, sizeof *canvas->framebuffers);
    glGenFramebuffers(layers, canvas->framebuffers);
    open_masks();
    glDisable(GL_SCISSOR_TEST);
    for (int i = 0; i < layers; i++) {
        glBindFramebuffer(GL_FRAMEBUFFER, canvas->framebuffers[i]);
        if (canvas->layers > 0) {
            glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                gl_texture(canvas), 0, i);
        } else {
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D,
                gl_texture(canvas), 0);
        }
        glClearBufferfv(GL_COLOR, 0, (float[4]){ 0, 0, 0, 0 });
    }
    glEnable(GL_SCISSOR_TEST);
    bind_framebuffer();
}

// The name that OpenGL has for it, to write in it. sokol_gfx can not see what OpenGL writes, so it
// is told here that the image has something in it.
static GLuint gl_texture(const emu_texture *texture) {
    _sg_image_t *image = _sg_lookup_image(texture->image.id);
    image->cmn.validate.has_content = true;
    return image->gl.tex[0];
}

static void write_pixels(emu_texture *texture, const void *pixels, int rows) {
    GLenum type = texture->kind == 'f' ? GL_FLOAT : GL_UNSIGNED_BYTE;
    _sg_gl_cache_store_texture_sampler_binding(0);
    _sg_gl_cache_bind_texture_sampler(0, GL_TEXTURE_2D, gl_texture(texture), 0);
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, texture->width, rows, GL_RGBA, type, pixels);
    _sg_gl_cache_restore_texture_sampler_binding(0);
}

// With nothing in it. "Unsealed" is how sokol_gfx makes one that is given no bytes, and only after
// it is sealed can it be drawn: what changes it is write_buffer.
static sg_buffer new_buffer(size_t size, bool has_indices) {
    sg_buffer buffer = sg_make_buffer(&(sg_buffer_desc){
        .size = size,
        .usage = {
            .vertex_buffer = !has_indices, .index_buffer = has_indices, .write_unsealed = true,
        },
    });
    sg_seal_buffer(buffer);
    return buffer;
}

// GL_COPY_WRITE_BUFFER is a place that nobody draws from: what is bound stays bound.
static void write_buffer(sg_buffer buffer, const void *bytes, size_t size, size_t offset) {
    const _sg_buffer_t *found = _sg_lookup_buffer(buffer.id);
    if (!found) {
        return;
    }
    glBindBuffer(GL_COPY_WRITE_BUFFER, found->gl.buf[0]);
    if (offset == 0) {
        // a write from the start forgets all that was there: it gets new memory, because the card
        // can still be reading the old one
        glBufferData(GL_COPY_WRITE_BUFFER, found->cmn.size, NULL, GL_DYNAMIC_DRAW);
    }
    glBufferSubData(GL_COPY_WRITE_BUFFER, (GLintptr)offset, (GLsizeiptr)size, bytes);
}

// Gives each uniform its place in the values of the shader. The ones of a group are one block of
// sokol_gfx, so they come one after the other in the list.
static void add_uniforms(emu_shader *shader, sg_shader_desc *wanted, const emu_uniform *uniforms,
    int count) {
    size_t total = 0; // floats
    int members[SG_MAX_UNIFORMBLOCK_BINDSLOTS] = { 0 }; // uniforms already in each group
    for (int i = 0; i < count; i++) {
        const emu_uniform *uniform = &uniforms[i];
        uniform_group *group = &shader->groups[uniform->group];
        size_t size = (size_t)uniform->width * (size_t)uniform->count;
        if (!group->is_used) {
            group->is_used = true;
            group->has_changed = true;
            group->start = total;
        }
        shader->starts[i] = total;
        group->size += size;
        total += size;

        sg_shader_uniform_block *block = &wanted->uniform_blocks[uniform->group];
        int member = members[uniform->group]++;
        block->stage = uniform->stage == 'v' ? SG_SHADERSTAGE_VERTEX : SG_SHADERSTAGE_FRAGMENT;
        block->size = (uint32_t)(group->size * sizeof(float));
        block->glsl_uniforms[member] = (sg_glsl_shader_uniform){
            .type = uniform_type(uniform->width),
            .array_count = (uint16_t)uniform->count,
            .glsl_name = uniform->name,
        };
    }
    shader->values = calloc(total + 1, sizeof(float));
}

static sg_uniform_type uniform_type(int width) {
    switch (width) {
        case 1: return SG_UNIFORMTYPE_FLOAT;
        case 2: return SG_UNIFORMTYPE_FLOAT2;
        case 4: return SG_UNIFORMTYPE_FLOAT4;
        default: return SG_UNIFORMTYPE_MAT4;
    }
}

static void add_sampler(emu_shader *shader, sg_shader_desc *wanted, const emu_sampler *sampler) {
    int slot = shader->sampler_count++;
    sg_shader_stage stage = sampler->stage == 'v'
        ? SG_SHADERSTAGE_VERTEX : SG_SHADERSTAGE_FRAGMENT;
    shader->sampler_kinds[slot] = sampler->kind;
    wanted->views[slot].texture = (sg_shader_texture_view){
        .stage = stage,
        .image_type = sampler->kind == 'a' ? SG_IMAGETYPE_ARRAY : SG_IMAGETYPE_2D,
        .sample_type = SG_IMAGESAMPLETYPE_FLOAT,
    };
    wanted->samplers[slot] = (sg_shader_sampler){
        .stage = stage,
        .sampler_type = SG_SAMPLERTYPE_FILTERING,
    };
    wanted->texture_sampler_pairs[slot] = (sg_shader_texture_sampler_pair){
        .stage = stage,
        .view_slot = (uint8_t)slot,
        .sampler_slot = (uint8_t)slot,
        .glsl_name = sampler->name,
    };
}

// Opens the pass of the canvas of `state`, if it is not the open one.
static void use_pass(const emu_state *state) {
    bool has_stencil = state->has_stencil != 0;
    if (pass.is_open && pass.canvas == state->canvas && pass.layer == state->layer
        && pass.has_stencil == has_stencil && pass.stencil_canvas == state->stencil_canvas) {
        return;
    }
    end_pass();

    emu_target_size(state, &pass.width, &pass.height);
    pass.samples = state->canvas ? state->canvas->samples : 1;
    sg_pass wanted = {
        .action = {
            .colors[0] = { .load_action = SG_LOADACTION_LOAD,
                .store_action = SG_STOREACTION_STORE },
            .depth = { SG_LOADACTION_DONTCARE, SG_STOREACTION_DONTCARE, 0 },
            .stencil = { SG_LOADACTION_LOAD, SG_STOREACTION_STORE, 0 },
        },
    };
    if (state->canvas) {
        attach_canvas(&wanted, state);
    } else {
        wanted.swapchain = (sg_swapchain){
            .width = pass.width,
            .height = pass.height,
            .sample_count = 1,
            .color_format = SG_PIXELFORMAT_RGBA8,
            .depth_format = SG_PIXELFORMAT_NONE,
            .gl.framebuffer = gpu.screen,
        };
    }

    sg_begin_pass(&wanted);
    pass.is_open = true;
    pass.canvas = state->canvas;
    pass.layer = state->layer;
    pass.has_stencil = has_stencil;
    pass.stencil_canvas = state->stencil_canvas;

    // the draws of the new pass set all of this again
    pass.pipeline = 0;
    pass.shader = NULL;
    pass.has_scissor = false;
}

// The canvas of `state` and its stencil. What was never drawn on is cleared first.
static void attach_canvas(sg_pass *wanted, const emu_state *state) {
    emu_texture *canvas = state->canvas;
    wanted->attachments.colors[0] = canvas->targets[state->layer];
    wanted->attachments.resolves[0] = canvas->resolve;
    if (canvas->is_unset) {
        wanted->action.colors[0].load_action = SG_LOADACTION_CLEAR;
        wanted->action.colors[0].clear_value = (sg_color){ 0, 0, 0, 0 };
        canvas->is_unset = false;
    }

    // a lent stencil comes with what its last user left
    emu_texture *stencil = state->stencil_canvas;
    if (state->has_stencil) {
        stencil = lend_stencil(pass.width, pass.height, pass.samples);
        wanted->action.stencil.load_action = SG_LOADACTION_CLEAR;
    } else if (stencil && stencil->is_unset) {
        wanted->action.stencil.load_action = SG_LOADACTION_CLEAR;
        stencil->is_unset = false;
    }
    if (stencil) {
        wanted->attachments.depth_stencil = stencil->targets[0];
    }
}

static void end_pass(void) {
    if (pass.is_open) {
        sg_end_pass();
        pass.is_open = false;
    }
}

static emu_texture *lend_stencil(int width, int height, int samples) {
    int place = 0;
    for (int i = 0; i < MAX_LENT; i++) {
        emu_texture *lent = gpu.lent[i];
        if (lent && lent->width == width && lent->height == height && lent->samples == samples) {
            lent->frame = gpu.frame;
            return lent;
        }
        // a free place, or else the one that was used the longest ago
        emu_texture *worst = gpu.lent[place];
        if (worst && (!lent || lent->frame < worst->frame)) {
            place = i;
        }
    }
    if (gpu.lent[place]) {
        emu_texture_free(gpu.lent[place]);
    }
    gpu.lent[place] = emu_canvas_new('s', width, height, 0, samples);
    if (gpu.lent[place]) {
        gpu.lent[place]->frame = gpu.frame;
    }
    return gpu.lent[place];
}

static void free_lent_stencils(void) {
    for (int i = 0; i < MAX_LENT; i++) {
        if (gpu.lent[i] && gpu.frame - gpu.lent[i]->frame > LENT_FRAMES) {
            emu_texture_free(gpu.lent[i]);
            gpu.lent[i] = NULL;
        }
    }
}

// For OpenGL to clear all of a pixel, whatever the last pipeline wrote. This undoes a part of that
// pipeline, so it is forgotten, here and in sokol_gfx: the next draw sets all of it again.
static void open_masks(void) {
    if (_sg.gl.cache.color_write_mask[0] != SG_COLORMASK_RGBA) {
        _sg.gl.cache.color_write_mask[0] = SG_COLORMASK_RGBA;
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        _sg.gl.cache.cur_pip = _sg_sref(0);
        pass.pipeline = 0;
    }
    if (_sg.gl.cache.stencil.write_mask != 0xFF) {
        _sg.gl.cache.stencil.write_mask = 0xFF;
        glStencilMask(0xFF);
        _sg.gl.cache.cur_pip = _sg_sref(0);
        pass.pipeline = 0;
    }
}

// Back to the one of the open pass.
static void bind_framebuffer(void) {
    if (pass.is_open) {
        glBindFramebuffer(GL_FRAMEBUFFER, pass.canvas ? _sg.gl.fb : gpu.screen);
    }
}

// Sets what is not set yet for a draw in the open pass. `matrix` is a, b, c, d, tx, ty.
static void prepare(const emu_state *state, emu_shader *shader, sg_index_type index_type,
    const float *matrix, uint32_t vertices, uint32_t indices) {
    bool can_mask = pass.has_stencil || pass.stencil_canvas;
    int stencil = can_mask ? state->stencil : EMU_STENCIL_OFF;
    bool is_painting = stencil <= EMU_STENCIL_EQUAL; // the ones after it only change the stencil

    // all that a pipeline depends on, in the bits of a number. The first keeps it from being 0
    uint32_t key = 1u
        | (uint32_t)index_type << 1
        | (uint32_t)(is_painting ? state->blend : 0) << 3
        | (uint32_t)(is_painting && state->is_straight ? 1 : 0) << 6
        | (uint32_t)stencil << 7
        | (uint32_t)(can_mask ? 1 : 0) << 10
        | (uint32_t)pass.samples << 11
        | (uint32_t)shader->number << 18;
    if (key != pass.pipeline) {
        sg_apply_pipeline(pipeline_for(key, state, shader, index_type));
        pass.pipeline = key;
        pass.level = -1;
    }
    if (stencil != EMU_STENCIL_OFF && state->level != pass.level) {
        sg_apply_stencil_ref((uint8_t)state->level);
        pass.level = state->level;
    }

    send_scissor(state);
    send_uniforms(shader, matrix);
    bind_all(shader, vertices, indices);
}

// The one of that key, made the first time it is asked for.
static sg_pipeline pipeline_for(uint32_t key, const emu_state *state, emu_shader *shader,
    sg_index_type index_type) {
    // the highest 10 bits of the product: a place from 0 to MAX_PIPELINES - 1
    // https://en.wikipedia.org/wiki/Hash_function
    uint32_t place = (key * 2654435761u) >> 22;
    while (gpu.pipelines[place].key != 0 && gpu.pipelines[place].key != key) {
        place = (place + 1) % MAX_PIPELINES;
    }
    pipeline_entry *entry = &gpu.pipelines[place];
    if (entry->key == 0) {
        entry->key = key;
        entry->id = make_pipeline(state, shader, index_type);
    }
    return entry->id;
}

static sg_pipeline make_pipeline(const emu_state *state, emu_shader *shader,
    sg_index_type index_type) {
    bool can_mask = pass.has_stencil || pass.stencil_canvas;
    int stencil = can_mask ? state->stencil : EMU_STENCIL_OFF;
    return sg_make_pipeline(&(sg_pipeline_desc){
        .shader = shader->id,
        .layout = {
            .buffers[0].stride = VERTEX_SIZE,
            .attrs = {
                [0] = { .offset = offsetof(vertex, x), .format = SG_VERTEXFORMAT_FLOAT2 },
                [1] = { .offset = offsetof(vertex, u), .format = SG_VERTEXFORMAT_FLOAT2 },
                [2] = { .offset = offsetof(vertex, instance), .format = SG_VERTEXFORMAT_USHORT2N },
                [3] = { .offset = offsetof(vertex, color), .format = SG_VERTEXFORMAT_UBYTE4N },
            },
        },
        .index_type = index_type,
        .sample_count = pass.samples,
        .depth.pixel_format = can_mask ? SG_PIXELFORMAT_DEPTH_STENCIL : SG_PIXELFORMAT_NONE,
        .stencil = stencil_of(stencil),
        .colors[0] = {
            .pixel_format = SG_PIXELFORMAT_RGBA8,
            .write_mask = stencil <= EMU_STENCIL_EQUAL ? SG_COLORMASK_RGBA : SG_COLORMASK_NONE,
            .blend = blend_of(state),
        },
    });
}

static sg_blend_state blend_of(const emu_state *state) {
    typedef struct { sg_blend_factor from, to, from_alpha; sg_blend_op op; } mode;
    static const mode MODES[] = {
        [EMU_BLEND_ALPHA] = { SG_BLENDFACTOR_ONE, SG_BLENDFACTOR_ONE_MINUS_SRC_ALPHA,
            SG_BLENDFACTOR_ONE, SG_BLENDOP_ADD },
        [EMU_BLEND_ADD] = { SG_BLENDFACTOR_ONE, SG_BLENDFACTOR_ONE,
            SG_BLENDFACTOR_ZERO, SG_BLENDOP_ADD },
        [EMU_BLEND_SUBTRACT] = { SG_BLENDFACTOR_ONE, SG_BLENDFACTOR_ONE,
            SG_BLENDFACTOR_ZERO, SG_BLENDOP_REVERSE_SUBTRACT },
        [EMU_BLEND_MULTIPLY] = { SG_BLENDFACTOR_DST_COLOR, SG_BLENDFACTOR_ZERO,
            SG_BLENDFACTOR_DST_COLOR, SG_BLENDOP_ADD },
        [EMU_BLEND_SCREEN] = { SG_BLENDFACTOR_ONE, SG_BLENDFACTOR_ONE_MINUS_SRC_COLOR,
            SG_BLENDFACTOR_ONE, SG_BLENDOP_ADD },
        [EMU_BLEND_LIGHTEN] = { SG_BLENDFACTOR_ONE, SG_BLENDFACTOR_ONE,
            SG_BLENDFACTOR_ONE, SG_BLENDOP_MAX },
        [EMU_BLEND_DARKEN] = { SG_BLENDFACTOR_ONE, SG_BLENDFACTOR_ONE,
            SG_BLENDFACTOR_ONE, SG_BLENDOP_MIN },
        [EMU_BLEND_REPLACE] = { SG_BLENDFACTOR_ONE, SG_BLENDFACTOR_ZERO,
            SG_BLENDFACTOR_ONE, SG_BLENDOP_ADD },
    };
    const mode *wanted = &MODES[state->blend];

    // the modes that take the color as it is expect it multiplied by its alpha: if it is not, the
    // card does it here
    bool multiplies = state->is_straight && wanted->from == SG_BLENDFACTOR_ONE;
    return (sg_blend_state){
        .enabled = true,
        .src_factor_rgb = multiplies ? SG_BLENDFACTOR_SRC_ALPHA : wanted->from,
        .dst_factor_rgb = wanted->to,
        .op_rgb = wanted->op,
        .src_factor_alpha = wanted->from_alpha,
        .dst_factor_alpha = wanted->to,
        .op_alpha = wanted->op,
    };
}

static sg_stencil_state stencil_of(int stencil) {
    static const sg_stencil_op OPS[] = {
        [EMU_STENCIL_OFF] = SG_STENCILOP_KEEP,
        [EMU_STENCIL_EQUAL] = SG_STENCILOP_KEEP,
        [EMU_STENCIL_REPLACE] = SG_STENCILOP_REPLACE,
        [EMU_STENCIL_INCREMENT] = SG_STENCILOP_INCR_CLAMP,
        [EMU_STENCIL_DECREMENT] = SG_STENCILOP_DECR_CLAMP,
    };
    sg_stencil_face_state face = {
        .compare = stencil == EMU_STENCIL_EQUAL ? SG_COMPAREFUNC_EQUAL : SG_COMPAREFUNC_ALWAYS,
        .fail_op = SG_STENCILOP_KEEP,
        .depth_fail_op = SG_STENCILOP_KEEP,
        .pass_op = OPS[stencil],
    };
    return (sg_stencil_state){
        .enabled = stencil != EMU_STENCIL_OFF,
        .front = face,
        .back = face,
        .read_mask = 0xFF,
        .write_mask = 0xFF,
    };
}

static void send_scissor(const emu_state *state) {
    if (!state->has_scissor) {
        if (pass.has_scissor) {
            sg_apply_scissor_rect(0, 0, pass.width, pass.height, true);
            pass.has_scissor = false;
        }
        return;
    }
    if (pass.has_scissor && pass.left == state->left && pass.top == state->top
        && pass.scissor_width == state->width && pass.scissor_height == state->height) {
        return;
    }
    pass.has_scissor = true;
    pass.left = state->left;
    pass.top = state->top;
    pass.scissor_width = state->width;
    pass.scissor_height = state->height;
    // `top` counts from the first row, which only in the window is not the first one of OpenGL
    sg_apply_scissor_rect(pass.left, pass.top, pass.scissor_width, pass.scissor_height,
        pass.canvas == NULL);
}

static void send_uniforms(emu_shader *shader, const float *matrix) {
    float width = (float)pass.width, height = (float)pass.height;
    float down = pass.canvas ? 1 : -1; // in the window OpenGL counts y from the bottom
    float view[VIEW_FLOATS] = {
        matrix[0], matrix[1], matrix[2], matrix[3], matrix[4], matrix[5], 0, 0,
        2 / width, 2 * down / height, -1, -down,
    };
    // a shader keeps what it was sent, also while others are in use
    if (memcmp(view, shader->view, sizeof view) != 0) {
        memcpy(shader->view, view, sizeof view);
        sg_apply_uniforms(0, &SG_RANGE(view));
    }

    for (int i = 1; i < SG_MAX_UNIFORMBLOCK_BINDSLOTS; i++) {
        uniform_group *group = &shader->groups[i];
        if (!group->is_used || !group->has_changed) {
            continue;
        }
        group->has_changed = false;
        if (group->count > 0) {
            // less than all of it: sokol_gfx sends as many as it has written here
            _sg_lookup_shader(shader->id.id)->gl.uniform_blocks[i].uniforms[0].count =
                (uint16_t)group->count;
        }
        sg_range range = { shader->values + group->start, group->size * sizeof(float) };
        sg_apply_uniforms(i, &range);
    }
}

static void bind_all(emu_shader *shader, uint32_t vertices, uint32_t indices) {
    if (pass.shader == shader && pass.vertices == vertices && pass.indices == indices) {
        return;
    }
    sg_bindings wanted = {
        .vertex_buffers[0].id = vertices,
        .index_buffer.id = indices,
    };
    for (int i = 0; i < shader->sampler_count; i++) {
        emu_texture *texture = shader->textures[i];
        if (!texture) {
            texture = shader->sampler_kinds[i] == 'a' ? gpu.empty_array : gpu.white;
        }
        wanted.views[i] = texture->view;
        wanted.samplers[i] = texture->is_smooth ? gpu.smooth : gpu.sharp;
    }
    sg_apply_bindings(&wanted);
    pass.shader = shader;
    pass.vertices = vertices;
    pass.indices = indices;
}

// `box` is x0, y0, x1, y1 in the coordinates of the state, and `part` the same in the texture.
static void add_quad(const emu_state *state, emu_texture *texture, const float *box,
    const float *part) {
    // where the x and the y of each vertex are, in `box` and in `part`
    static const int CORNERS[QUAD_VERTICES][2] = {
        { 0, 1 }, { 0, 3 }, { 2, 1 },
        { 2, 1 }, { 0, 3 }, { 2, 3 },
    };
    bool is_full = quads.count == MAX_QUADS * QUAD_VERTICES;
    if (is_full || quads.texture != texture || !wants_same(&quads.state, state)) {
        flush_quads();
    }
    if (quads.count == 0) {
        quads.state = *state;
        quads.texture = texture;
    }

    uint8_t color[4];
    for (int i = 0; i < 4; i++) {
        color[i] = to_byte(state->color[i]);
    }
    for (int i = 0; i < QUAD_VERTICES; i++) {
        int across = CORNERS[i][0], down = CORNERS[i][1];
        double x = box[across], y = box[down];
        vertex *added = &quads.list[quads.count++];
        added->x = (float)(state->a * x + state->c * y + state->tx);
        added->y = (float)(state->b * x + state->d * y + state->ty);
        added->u = part[across];
        added->v = part[down];
        added->instance = 0;
        added->paint = 0;
        memcpy(added->color, color, sizeof color);
    }
}

// From 0 to 1 -> from 0 to 255.
static uint8_t to_byte(float value) {
    if (value < 0) {
        value = 0;
    } else if (value > 1) {
        value = 1;
    }
    return (uint8_t)(value * 255 + 0.5f);
}

// Whether two states differ only in what a quad has in its vertices: place and color.
static bool wants_same(const emu_state *a, const emu_state *b) {
    return a->canvas == b->canvas && a->layer == b->layer
        && a->has_stencil == b->has_stencil && a->stencil_canvas == b->stencil_canvas
        && a->shader == b->shader && a->blend == b->blend && a->is_straight == b->is_straight
        && a->stencil == b->stencil && a->level == b->level
        && has_same_scissor(a, b);
}

static bool has_same_scissor(const emu_state *a, const emu_state *b) {
    if (a->has_scissor != b->has_scissor) {
        return false;
    }
    if (!a->has_scissor) {
        return true; // what is left in the fields says nothing
    }
    return a->left == b->left && a->top == b->top
        && a->width == b->width && a->height == b->height;
}

static void flush_quads(void) {
    if (quads.count == 0) {
        return;
    }
    int count = quads.count;
    int size = count * VERTEX_SIZE;
    quads.count = 0; // what is called from here can flush too

    // copy them to the ring, after what the card was already given, or to new memory when it ends.
    // The card reads none of that part, so there is no need to wait for it (UNSYNCHRONIZED)
    GLbitfield how = GL_MAP_WRITE_BIT | GL_MAP_UNSYNCHRONIZED_BIT;
    glBindBuffer(GL_COPY_WRITE_BUFFER, _sg_lookup_buffer(quads.ring.id)->gl.buf[0]);
    if (quads.at + size > RING_SIZE) {
        glBufferData(GL_COPY_WRITE_BUFFER, RING_SIZE, NULL, GL_STREAM_DRAW);
        quads.at = 0;
    }
    void *room = glMapBufferRange(GL_COPY_WRITE_BUFFER, quads.at, size, how);
    memcpy(room, quads.list, (size_t)size);
    glUnmapBuffer(GL_COPY_WRITE_BUFFER);

    // draw them: their places are already in pixels, so the matrix changes nothing
    static const float NO_MATRIX[6] = { 1, 0, 0, 1, 0, 0 };
    emu_shader *shader = quads.state.shader ? quads.state.shader : gpu.plain;
    if (shader->textures[0] != quads.texture) {
        shader->textures[0] = quads.texture;
        pass.shader = NULL;
    }
    use_pass(&quads.state);
    prepare(&quads.state, shader, SG_INDEXTYPE_NONE, NO_MATRIX, quads.ring.id, 0);
    sg_draw(quads.at / VERTEX_SIZE, count, 1);
    quads.at += size;
    // a canvas can be freed, or drawn to, before the next one
    shader->textures[0] = NULL;
}

// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// The window, over sokol_app. What happens in it waits in a list until the program asks, once a
// frame (emu_next_event). What each system does in its own way is in a file of that system, and
// declared below.
// Reference: https://github.com/floooh/sokol/blob/master/sokol_app.h

#define ICO_HEAD 6 // bytes
#define ICO_ENTRY 16
#define ICON_MAX 64 // pixels
#define HEADLESS_WIDTH 1024 // of a pretended monitor, when there is no window
#define HEADLESS_HEIGHT 768
#define MAX_EVENTS 1024
#define MAX_CLIPBOARD (4 * 1024 * 1024) // bytes
#define DOUBLE_CLICK_SECONDS 0.5
#define DOUBLE_CLICK_PIXELS 32

static emu_program program;
static emu_event events[MAX_EVENTS]; // a ring
static int first_event, event_count;
static char *dropped_file;
static volatile sig_atomic_t was_told_to_end; // by a signal
static bool wants_to_end;

static struct {
    double time;
    float x, y;
    int button, presses;
} last_click;

static void run_headless(void); // emu_headless.c

// emu_linux.c, emu_windows.c and emu_mac.c
static void desktop_size(int *width, int *height);
static void maximize_window(void);
static void set_vsync(bool is_on);

// the keyboard: emu_linux.c, and emu_keys.c for the other two
static void release_keys(void);
#ifdef __linux__
static bool on_native_event(const void *given);
#else
static void on_key(const sapp_event *event);
#endif

static void on_start(void), on_frame(void), on_stop(void), on_event(const sapp_event *event);
static void on_signal(int number);
static void on_button(const sapp_event *event);
static void count_press(int button, float x, float y);
static void add_text(int kind, const char *text);
static emu_event *add_event(int kind);
static uint8_t *icon_pixels(const uint8_t *file, size_t size, const uint8_t *entry,
    int *width, int *height);

void emu_run(const emu_program *given) {
    program = *given;
    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);
#ifdef _WIN32
    timeBeginPeriod(1); // or else emu_sleep can take 15 ms more than it was asked
#else
    signal(SIGPIPE, SIG_IGN); // writing to a closed pipe is an error, not the end of the program
#endif
    if (is_headless()) {
        run_headless();
        return;
    }
    sapp_run(&(sapp_desc){
        .init_cb = on_start,
        .frame_cb = on_frame,
        .cleanup_cb = on_stop,
        .event_cb = on_event,
        .window_title = program.title,
        .width = program.width,
        .height = program.height,
        .depth_format = SAPP_PIXELFORMAT_NONE, // the movie is drawn on a canvas that has its own
        .disable_vsync = true, // until emu_window_set_vsync
#ifdef __APPLE__
        .gl = { .major_version = 4, .minor_version = 1 }, // the only one it has with GLSL 3.30
#else
        .gl = { .major_version = 3, .minor_version = 3 },
#endif
#ifdef __linux__
        .x11.native_event_cb = on_native_event,
#endif
        .win32.console_attach = true, // what is printed is seen when it is run from a terminal
        .enable_clipboard = true,
        .clipboard_size = MAX_CLIPBOARD,
        .enable_dragndrop = true,
        .logger.func = slog_func,
    });
}

void emu_quit(void) {
    wants_to_end = true;
}

int emu_next_event(emu_event *event) {
    if (event_count == 0) {
        return 0;
    }
    *event = events[first_event];
    first_event = (first_event + 1) % MAX_EVENTS;
    event_count--;
    return 1;
}

const char *emu_dropped_file(void) {
    return dropped_file;
}

int emu_window_width(void) {
    return is_headless() ? program.width : sapp_width();
}

int emu_window_height(void) {
    return is_headless() ? program.height : sapp_height();
}

void emu_desktop_size(int *width, int *height) {
    if (is_headless()) {
        *width = HEADLESS_WIDTH;
        *height = HEADLESS_HEIGHT;
        return;
    }
    desktop_size(width, height);
}

void emu_window_maximize(void) {
    if (!is_headless()) {
        maximize_window();
    }
}

int emu_window_is_fullscreen(void) {
    return !is_headless() && sapp_is_fullscreen();
}

void emu_window_set_fullscreen(int is_fullscreen) {
    if (!is_headless() && sapp_is_fullscreen() != (is_fullscreen != 0)) {
        sapp_toggle_fullscreen();
    }
}

void emu_window_set_vsync(int is_on) {
    if (!is_headless()) {
        set_vsync(is_on != 0);
    }
}

// `file` is an .ico with a PNG of each size. The ones above ICON_MAX are left out: some panels
// (Cinnamon) take the one nearest to 96 and shrink it to 32 with no filter, which only looks well
// from exactly twice the size.
// https://learn.microsoft.com/en-us/previous-versions/ms997538(v=msdn.10)
void emu_window_set_icon(const uint8_t *file, size_t size) {
    if (is_headless() || size < ICO_HEAD) {
        return;
    }
    sapp_icon_desc icon = { 0 };
    int count = file[4] | file[5] << 8;
    int added = 0;
    for (int i = 0; i < count && added < SAPP_MAX_ICONIMAGES; i++) {
        const uint8_t *entry = file + ICO_HEAD + i * ICO_ENTRY;
        if (entry + ICO_ENTRY > file + size) {
            break;
        }
        int width, height;
        uint8_t *pixels = icon_pixels(file, size, entry, &width, &height);
        if (pixels) {
            icon.images[added++] = (sapp_image_desc){
                .width = width,
                .height = height,
                .pixels = { pixels, (size_t)width * (size_t)height * 4 },
            };
        }
    }
    if (added > 0) {
        sapp_set_icon(&icon);
    }
    for (int i = 0; i < added; i++) {
        stbi_image_free((void *)icon.images[i].pixels.ptr);
    }
}

void emu_window_set_cursor(int cursor) {
    static const sapp_mouse_cursor CURSORS[] = {
        [EMU_CURSOR_ARROW] = SAPP_MOUSECURSOR_ARROW,
        [EMU_CURSOR_HAND] = SAPP_MOUSECURSOR_POINTING_HAND,
        [EMU_CURSOR_IBEAM] = SAPP_MOUSECURSOR_IBEAM,
    };
    if (!is_headless()) {
        sapp_set_mouse_cursor(CURSORS[cursor]);
    }
}

void emu_window_show_cursor(int is_shown) {
    if (!is_headless()) {
        sapp_show_mouse(is_shown != 0);
    }
}

void emu_set_clipboard(const char *text) {
    if (!is_headless()) {
        sapp_set_clipboard_string(text);
    }
}

const char *emu_clipboard(void) {
    return is_headless() ? "" : sapp_get_clipboard_string();
}

static void on_signal(int number) {
    (void)number;
    was_told_to_end = 1;
}

static void on_start(void) {
    start_gpu(0);
    program.start();
}

static void on_frame(void) {
    program.frame();
    end_gpu_frame();
    if (was_told_to_end || wants_to_end) {
        sapp_quit();
    }
}

static void on_stop(void) {
    program.stop();
    close_audio();
    stop_gpu();
}

static void on_event(const sapp_event *event) {
    switch (event->type) {
        case SAPP_EVENTTYPE_MOUSE_MOVE: {
            emu_event *added = add_event(EMU_EVENT_MOUSE_MOVE);
            added->x = event->mouse_x;
            added->y = event->mouse_y;
            break;
        }
        case SAPP_EVENTTYPE_MOUSE_DOWN:
        case SAPP_EVENTTYPE_MOUSE_UP:
            on_button(event);
            break;
        case SAPP_EVENTTYPE_MOUSE_SCROLL: {
            emu_event *added = add_event(EMU_EVENT_WHEEL);
            added->x = event->scroll_x;
            added->y = event->scroll_y;
            break;
        }
        case SAPP_EVENTTYPE_FILES_DROPPED:
            free(dropped_file);
            dropped_file = strdup(sapp_get_dropped_file_path(0));
            add_event(EMU_EVENT_DROP);
            break;
#ifndef __linux__
        case SAPP_EVENTTYPE_KEY_DOWN:
        case SAPP_EVENTTYPE_KEY_UP:
        case SAPP_EVENTTYPE_CHAR:
            on_key(event);
            break;
#endif
        case SAPP_EVENTTYPE_UNFOCUSED:
            release_keys();
            break;
        default:
            break;
    }
}

static void on_button(const sapp_event *event) {
    static const int BUTTONS[] = {
        [SAPP_MOUSEBUTTON_LEFT] = 1, [SAPP_MOUSEBUTTON_RIGHT] = 2, [SAPP_MOUSEBUTTON_MIDDLE] = 3,
    };
    if (event->mouse_button > SAPP_MOUSEBUTTON_MIDDLE) {
        return;
    }
    int button = BUTTONS[event->mouse_button];
    float x = event->mouse_x, y = event->mouse_y;
    bool is_press = event->type == SAPP_EVENTTYPE_MOUSE_DOWN;
    if (is_press) {
        count_press(button, x, y);
    }

    emu_event *added = add_event(is_press ? EMU_EVENT_MOUSE_DOWN : EMU_EVENT_MOUSE_UP);
    added->x = x;
    added->y = y;
    added->button = button;
    added->presses = button == last_click.button ? last_click.presses : 1;
}

// A press is one more in a row when it comes soon after the last, near it and with the same button.
static void count_press(int button, float x, float y) {
    double now = emu_time();
    bool is_again = button == last_click.button
        && now - last_click.time < DOUBLE_CLICK_SECONDS
        && fabsf(x - last_click.x) < DOUBLE_CLICK_PIXELS
        && fabsf(y - last_click.y) < DOUBLE_CLICK_PIXELS;
    last_click.presses = is_again ? last_click.presses + 1 : 1;
    last_click.time = now;
    last_click.button = button;
    last_click.x = x;
    last_click.y = y;
}

static void add_text(int kind, const char *text) {
    emu_event *added = add_event(kind);
    snprintf(added->text, sizeof added->text, "%s", text);
}

// Adds an empty event to the ring, for the caller to fill. When it is full the oldest is lost.
static emu_event *add_event(int kind) {
    if (event_count == MAX_EVENTS) {
        first_event = (first_event + 1) % MAX_EVENTS;
        event_count--;
    }
    emu_event *added = &events[(first_event + event_count) % MAX_EVENTS];
    event_count++;
    memset(added, 0, sizeof *added);
    added->kind = kind;
    return added;
}

// The picture of an entry of an .ico. NULL when it is damaged or bigger than ICON_MAX.
static uint8_t *icon_pixels(const uint8_t *file, size_t size, const uint8_t *entry,
    int *width, int *height) {
    uint32_t length, start;
    memcpy(&length, entry + 8, sizeof length);
    memcpy(&start, entry + 12, sizeof start);
    if (start > size || length > size - start) {
        return NULL;
    }
    uint8_t *pixels = stbi_load_from_memory(file + start, (int)length, width, height, NULL, 4);
    if (pixels && *width > ICON_MAX) {
        stbi_image_free(pixels);
        return NULL;
    }
    return pixels;
}


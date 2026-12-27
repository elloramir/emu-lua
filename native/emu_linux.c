// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// What is only of Linux: its side of the window, over X11. The rest of the system is in
// emu_posix.c.
//
// The keyboard is read here, from the X11 events that sokol_app hands to `on_native_event`.
// There sokol_app does not join an accent with its letter, as most languages need, nor does it say
// what a key writes. Here a key is named after the letter it has in the layout of the person.
// Reference: https://www.x.org/releases/current/doc/libX11/libX11/libX11.html#Input_Method_Overview

#include <X11/XKBlib.h>
#include <dlfcn.h>
#include <locale.h>

#define CLASS_NAME "emu-lua"
#define KEY_COUNT 256

// XineramaScreenInfo, whose header may not be installed.
typedef struct xinerama_monitor {
    int number;
    short x, y, width, height;
} xinerama_monitor;

typedef xinerama_monitor *(*xinerama_query)(Display *display, int *count);

typedef struct key_name {
    KeySym symbol;
    const char *name;
} key_name;

// The keys that are not named after the character they write.
static const key_name KEY_NAMES[] = {
    { XK_Return, "return" }, { XK_Escape, "escape" }, { XK_BackSpace, "backspace" },
    { XK_Tab, "tab" }, { XK_ISO_Left_Tab, "tab" }, { XK_space, "space" },
    { XK_Delete, "delete" }, { XK_Insert, "insert" }, { XK_Home, "home" }, { XK_End, "end" },
    { XK_Page_Up, "pageup" }, { XK_Page_Down, "pagedown" },
    { XK_Left, "left" }, { XK_Up, "up" }, { XK_Right, "right" }, { XK_Down, "down" },
    { XK_Caps_Lock, "capslock" }, { XK_Num_Lock, "numlock" }, { XK_Scroll_Lock, "scrolllock" },
    { XK_Print, "printscreen" }, { XK_Pause, "pause" }, { XK_Menu, "menu" },
    { XK_Shift_L, "lshift" }, { XK_Shift_R, "rshift" },
    { XK_Control_L, "lctrl" }, { XK_Control_R, "rctrl" },
    { XK_Alt_L, "lalt" }, { XK_Alt_R, "ralt" }, { XK_ISO_Level3_Shift, "ralt" },
    { XK_Super_L, "lgui" }, { XK_Super_R, "rgui" },
    { XK_KP_Enter, "kpenter" }, { XK_KP_Add, "kp+" }, { XK_KP_Subtract, "kp-" },
    { XK_KP_Multiply, "kp*" }, { XK_KP_Divide, "kp/" }, { XK_KP_Equal, "kp=" },
    { XK_KP_Decimal, "kp." }, { XK_KP_Delete, "kp." }, { XK_KP_Separator, "kp," },
    { XK_KP_Insert, "kp0" }, { XK_KP_End, "kp1" }, { XK_KP_Down, "kp2" },
    { XK_KP_Page_Down, "kp3" }, { XK_KP_Left, "kp4" }, { XK_KP_Begin, "kp5" },
    { XK_KP_Right, "kp6" }, { XK_KP_Home, "kp7" }, { XK_KP_Up, "kp8" },
    { XK_KP_Page_Up, "kp9" },
};

static XIC input_context; // puts the accents on the letters
static bool is_input_open;
static bool is_down[KEY_COUNT]; // by keycode

static void open_input(void);
static void on_key(XKeyEvent *event);
static void add_typed_text(XKeyEvent *event);
static void name_of(XKeyEvent *event, char *name);
static bool main_monitor_size(Display *display, int *width, int *height);
static void set_window_state(const char *first, const char *second);

const char *emu_executable(void) {
    static char path[PATH_SIZE];
    ssize_t length = readlink("/proc/self/exe", path, sizeof path - 1);
    path[length > 0 ? length : 0] = 0;
    return path;
}

static void desktop_size(int *width, int *height) {
    Display *display = (Display *)sapp_x11_get_display();
    if (!main_monitor_size(display, width, height)) {
        *width = DisplayWidth(display, DefaultScreen(display));
        *height = DisplayHeight(display, DefaultScreen(display));
    }
}

static void maximize_window(void) {
    set_window_state("_NET_WM_STATE_MAXIMIZED_VERT", "_NET_WM_STATE_MAXIMIZED_HORZ");
}

static void set_vsync(bool is_on) {
    eglSwapInterval(eglGetCurrentDisplay(), is_on ? 1 : 0);
}

// Takes the place of XMapWindow in sokol_app (emu_libs.c). The desktop uses the class name to find
// the .desktop file of the program, and with it the icon and the menu entry.
// https://specifications.freedesktop.org/startup-notification-spec/latest/
static int show_window(Display *display, Window window) {
    XClassHint names = { .res_name = CLASS_NAME, .res_class = CLASS_NAME };
    XSetClassHint(display, window, &names);
    return XMapWindow(display, window);
}

// Sees every X11 event before sokol_app does. Answers true to hide the event from sokol_app.
static bool on_native_event(const void *given) {
    XEvent *event = (XEvent *)given;
    if (!is_input_open) {
        open_input();
    }
    // the input method kept this one for itself: an accent that waits for its letter, for example
    if (XFilterEvent(event, None)) {
        return true;
    }
    if (event->type == KeyPress || event->type == KeyRelease) {
        on_key(&event->xkey);
    } else if (event->type == FocusIn && input_context) {
        XSetICFocus(input_context);
    } else if (event->type == FocusOut && input_context) {
        XUnsetICFocus(input_context);
    }
    return false;
}

// When the window loses the focus, it no longer hears that a key went up: without this, a key held
// at that moment would stay down for ever.
static void release_keys(void) {
    for (int code = 0; code < KEY_COUNT; code++) {
        if (is_down[code]) {
            XKeyEvent event = {
                .type = KeyRelease,
                .display = (Display *)sapp_x11_get_display(),
                .keycode = (unsigned int)code,
            };
            on_key(&event);
        }
    }
}

static void open_input(void) {
    is_input_open = true;
    setlocale(LC_CTYPE, ""); // not LC_ALL: numbers must keep the point, and not get a comma
    XSetLocaleModifiers("");
    Display *display = (Display *)sapp_x11_get_display();
    Window window = (Window)sapp_x11_get_window();
    XIM method = XOpenIM(display, NULL, NULL, NULL);
    if (!method) {
        // the input method the person chose is not running: use the one built into X11
        XSetLocaleModifiers("@im=none");
        method = XOpenIM(display, NULL, NULL, NULL);
    }
    if (method) {
        input_context = XCreateIC(method, XNInputStyle, XIMPreeditNothing | XIMStatusNothing,
            XNClientWindow, window, XNFocusWindow, window, NULL);
    }
}

static void on_key(XKeyEvent *event) {
    char name[sizeof events[0].text];
    name_of(event, name);
    bool is_press = event->type == KeyPress;
    if (event->keycode < KEY_COUNT) {
        is_down[event->keycode] = is_press;
    }
    if (*name) {
        add_text(is_press ? EMU_EVENT_KEY_DOWN : EMU_EVENT_KEY_UP, name);
    }
    if (is_press) {
        add_typed_text(event);
    }
}

// What a press writes, with the accents in place. Many keys write nothing.
static void add_typed_text(XKeyEvent *event) {
    char text[sizeof events[0].text] = { 0 };
    KeySym symbol;
    int length;
    if (input_context) {
        Status status;
        length = Xutf8LookupString(input_context, event, text, sizeof text - 1, &symbol, &status);
        if (status == XBufferOverflow) {
            return;
        }
    } else {
        length = XLookupString(event, text, sizeof text - 1, &symbol, NULL);
    }
    text[length > 0 ? length : 0] = 0;

    // Return, Backspace, Delete and others write a control character, which is not text
    unsigned char first = (unsigned char)text[0];
    if (first >= ' ' && first != 127) {
        add_text(EMU_EVENT_TEXT, text);
    }
}

// The name in KEY_NAMES, or else what the key writes with no other held. `name` has the size of the
// text of an event, and is left empty when the event is of no key.
static void name_of(XKeyEvent *event, char *name) {
    name[0] = 0;
    if (event->keycode == 0) { // the input method made this event only to deliver text
        return;
    }
    int group = XkbGroupForCoreState(event->state);
    KeySym symbol = XkbKeycodeToKeysym(event->display, (KeyCode)event->keycode, group, 0);
    if (symbol == NoSymbol) {
        symbol = XkbKeycodeToKeysym(event->display, (KeyCode)event->keycode, 0, 0);
    }
    for (size_t i = 0; i < sizeof KEY_NAMES / sizeof *KEY_NAMES; i++) {
        if (KEY_NAMES[i].symbol == symbol) {
            strcpy(name, KEY_NAMES[i].name);
            return;
        }
    }
    if (symbol >= XK_F1 && symbol <= XK_F24) {
        sprintf(name, "f%d", (int)(symbol - XK_F1) + 1);
    } else if (symbol >= XK_KP_0 && symbol <= XK_KP_9) {
        sprintf(name, "kp%d", (int)(symbol - XK_KP_0));
    } else if (symbol > ' ' && symbol < 127) {
        name[0] = (char)tolower((int)symbol);
        name[1] = 0;
    } else {
        strcpy(name, "unknown");
    }
}

// X11 alone only knows the size of all the monitors together: Xinerama tells them apart. It is
// loaded by hand because not every machine has it, and stays open because X11 calls it at the end.
static bool main_monitor_size(Display *display, int *width, int *height) {
    void *library = dlopen("libXinerama.so.1", RTLD_LAZY);
    if (!library) {
        return false;
    }
    xinerama_query query = (xinerama_query)dlsym(library, "XineramaQueryScreens");
    int count = 0;
    xinerama_monitor *monitors = query ? query(display, &count) : NULL;
    if (!monitors) {
        return false;
    }
    if (count > 0) {
        *width = monitors[0].width;
        *height = monitors[0].height;
    }
    XFree(monitors);
    return count > 0;
}

// Asks the window manager for two states at once.
// https://specifications.freedesktop.org/wm-spec/latest/ar01s05.html#id-1.6.8
static void set_window_state(const char *first, const char *second) {
    Display *display = (Display *)sapp_x11_get_display();
    XEvent event = { .xclient = {
        .type = ClientMessage,
        .window = (Window)sapp_x11_get_window(),
        .message_type = XInternAtom(display, "_NET_WM_STATE", False),
        .format = 32,
        .data.l = {
            1, // add
            (long)XInternAtom(display, first, False),
            (long)XInternAtom(display, second, False),
            1, // asked by a program
        },
    } };
    XSendEvent(display, DefaultRootWindow(display), False,
        SubstructureNotifyMask | SubstructureRedirectMask, &event);
    XFlush(display);
}

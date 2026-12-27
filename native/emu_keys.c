// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// The keyboard on Windows and macOS, from the events of sokol_app: there it already knows what a
// key writes in the layout of the person. With X11 it does not, so Linux has its own keyboard
// (emu_linux.c).
//
// FIXME: on macOS an accent that is typed before its letter does not join it, as sokol_app reads
// the keys without the input method of the system.

typedef struct key_name {
    sapp_keycode code;
    const char *name;
} key_name;

// The keys that are not named after the character they write. They are the names of
// emu_linux.c.
static const key_name KEY_NAMES[] = {
    { SAPP_KEYCODE_ENTER, "return" }, { SAPP_KEYCODE_ESCAPE, "escape" },
    { SAPP_KEYCODE_BACKSPACE, "backspace" }, { SAPP_KEYCODE_TAB, "tab" },
    { SAPP_KEYCODE_SPACE, "space" }, { SAPP_KEYCODE_DELETE, "delete" },
    { SAPP_KEYCODE_INSERT, "insert" }, { SAPP_KEYCODE_HOME, "home" }, { SAPP_KEYCODE_END, "end" },
    { SAPP_KEYCODE_PAGE_UP, "pageup" }, { SAPP_KEYCODE_PAGE_DOWN, "pagedown" },
    { SAPP_KEYCODE_LEFT, "left" }, { SAPP_KEYCODE_UP, "up" }, { SAPP_KEYCODE_RIGHT, "right" },
    { SAPP_KEYCODE_DOWN, "down" }, { SAPP_KEYCODE_CAPS_LOCK, "capslock" },
    { SAPP_KEYCODE_NUM_LOCK, "numlock" }, { SAPP_KEYCODE_SCROLL_LOCK, "scrolllock" },
    { SAPP_KEYCODE_PAUSE, "pause" }, { SAPP_KEYCODE_PRINT_SCREEN, "printscreen" },
    { SAPP_KEYCODE_MENU, "menu" },
    { SAPP_KEYCODE_LEFT_SHIFT, "lshift" }, { SAPP_KEYCODE_RIGHT_SHIFT, "rshift" },
    { SAPP_KEYCODE_LEFT_CONTROL, "lctrl" }, { SAPP_KEYCODE_RIGHT_CONTROL, "rctrl" },
    { SAPP_KEYCODE_LEFT_ALT, "lalt" }, { SAPP_KEYCODE_RIGHT_ALT, "ralt" },
    { SAPP_KEYCODE_LEFT_SUPER, "lgui" }, { SAPP_KEYCODE_RIGHT_SUPER, "rgui" },
    { SAPP_KEYCODE_KP_ENTER, "kpenter" }, { SAPP_KEYCODE_KP_ADD, "kp+" },
    { SAPP_KEYCODE_KP_SUBTRACT, "kp-" }, { SAPP_KEYCODE_KP_MULTIPLY, "kp*" },
    { SAPP_KEYCODE_KP_DIVIDE, "kp/" }, { SAPP_KEYCODE_KP_EQUAL, "kp=" },
    { SAPP_KEYCODE_KP_DECIMAL, "kp." },
};

static char held_names[SAPP_MAX_KEYCODES][16]; // of the keys that are down, empty for the others

static void name_of(const sapp_event *event, char *name, size_t size);
static void add_typed_text(const sapp_event *event);

static void on_key(const sapp_event *event) {
    if (event->type == SAPP_EVENTTYPE_CHAR) {
        add_typed_text(event);
        return;
    }
    // goes up with the name it went down with, whatever shift did in the meantime
    char *name = held_names[event->key_code];
    if (event->type == SAPP_EVENTTYPE_KEY_DOWN) {
        name_of(event, name, sizeof held_names[0]);
        add_text(EMU_EVENT_KEY_DOWN, name);
    } else if (*name) {
        add_text(EMU_EVENT_KEY_UP, name);
        *name = 0;
    }
}

// When the window loses the focus, it no longer hears that a key went up: without this, a key held
// at that moment would stay down for ever.
static void release_keys(void) {
    for (int code = 0; code < SAPP_MAX_KEYCODES; code++) {
        if (held_names[code][0]) {
            add_text(EMU_EVENT_KEY_UP, held_names[code]);
            held_names[code][0] = 0;
        }
    }
}

// The name in KEY_NAMES, or else what the key writes with no other held.
static void name_of(const sapp_event *event, char *name, size_t size) {
    int code = event->key_code;
    for (size_t i = 0; i < sizeof KEY_NAMES / sizeof *KEY_NAMES; i++) {
        if (KEY_NAMES[i].code == event->key_code) {
            snprintf(name, size, "%s", KEY_NAMES[i].name);
            return;
        }
    }
    if (code >= SAPP_KEYCODE_F1 && code <= SAPP_KEYCODE_F24) {
        snprintf(name, size, "f%d", code - SAPP_KEYCODE_F1 + 1);
        return;
    } else if (code >= SAPP_KEYCODE_KP_0 && code <= SAPP_KEYCODE_KP_9) {
        snprintf(name, size, "kp%d", code - SAPP_KEYCODE_KP_0);
        return;
    }

    // `char_code` is of the layout but counts shift, which only for a letter is easy to undo. The
    // code of the others is the character of the key on an American keyboard.
    uint32_t letter = event->char_code;
    bool is_letter = letter < 128 && isalpha((int)letter);
    if (letter == 0 || (!is_letter && (event->modifiers & SAPP_MODIFIER_SHIFT))) {
        letter = (uint32_t)code;
    }
    if (letter > ' ' && letter < 127) {
        snprintf(name, size, "%c", tolower((int)letter));
    } else {
        snprintf(name, size, "unknown");
    }
}

// Return, Backspace and others write a control character, and a shortcut of macOS its letter: none
// of them is text.
static void add_typed_text(const sapp_event *event) {
    uint32_t code = event->char_code;
    if (code < ' ' || code == 127 || (event->modifiers & SAPP_MODIFIER_SUPER)) {
        return;
    }
    char text[5] = { 0 }; // UTF-8
    if (code < 0x80) {
        text[0] = (char)code;
    } else if (code < 0x800) {
        text[0] = (char)(0xC0 | code >> 6);
        text[1] = (char)(0x80 | (code & 0x3F));
    } else if (code < 0x10000) {
        text[0] = (char)(0xE0 | code >> 12);
        text[1] = (char)(0x80 | (code >> 6 & 0x3F));
        text[2] = (char)(0x80 | (code & 0x3F));
    } else {
        text[0] = (char)(0xF0 | code >> 18);
        text[1] = (char)(0x80 | (code >> 12 & 0x3F));
        text[2] = (char)(0x80 | (code >> 6 & 0x3F));
        text[3] = (char)(0x80 | (code & 0x3F));
    }
    add_text(EMU_EVENT_TEXT, text);
}

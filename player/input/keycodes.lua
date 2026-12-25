-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- From a key as LÖVE names it (https://love2d.org/wiki/KeyConstant) to the numbers a KeyboardEvent
-- has. The numbers are in flash/ui/keyboard.lua, by the names that scripts know them by.
KeyCodes = {}

local Keyboard = Bridge.Keyboard.statics

local CODES = {
    ["return"] = Keyboard.ENTER, kpenter = Keyboard.ENTER, -- never NUMPAD_ENTER
    escape = Keyboard.ESCAPE, space = Keyboard.SPACE, backspace = Keyboard.BACKSPACE,
    tab = Keyboard.TAB, delete = Keyboard.DELETE, insert = Keyboard.INSERT,
    home = Keyboard.HOME, ["end"] = Keyboard.END,
    pageup = Keyboard.PAGE_UP, pagedown = Keyboard.PAGE_DOWN,
    left = Keyboard.LEFT, up = Keyboard.UP, right = Keyboard.RIGHT, down = Keyboard.DOWN,
    capslock = Keyboard.CAPS_LOCK,
    lshift = Keyboard.SHIFT, rshift = Keyboard.SHIFT,
    lctrl = Keyboard.CONTROL, rctrl = Keyboard.CONTROL,
    lalt = Keyboard.ALTERNATE, ralt = Keyboard.ALTERNATE,

    [";"] = Keyboard.SEMICOLON, ["="] = Keyboard.EQUAL, [","] = Keyboard.COMMA,
    ["-"] = Keyboard.MINUS, ["."] = Keyboard.PERIOD, ["/"] = Keyboard.SLASH,
    ["`"] = Keyboard.BACKQUOTE, ["["] = Keyboard.LEFTBRACKET, ["\\"] = Keyboard.BACKSLASH,
    ["]"] = Keyboard.RIGHTBRACKET, ["'"] = Keyboard.QUOTE,

    ["kp*"] = Keyboard.NUMPAD_MULTIPLY, ["kp+"] = Keyboard.NUMPAD_ADD,
    ["kp-"] = Keyboard.NUMPAD_SUBTRACT, ["kp."] = Keyboard.NUMPAD_DECIMAL,
    ["kp/"] = Keyboard.NUMPAD_DIVIDE,
}
for digit = 0, 9 do
    CODES[tostring(digit)] = Keyboard["NUMBER_" .. digit]
    CODES["kp" .. digit] = Keyboard["NUMPAD_" .. digit]
end
for letter in ("abcdefghijklmnopqrstuvwxyz"):gmatch(".") do
    CODES[letter] = Keyboard[letter:upper()]
end
for number = 1, 15 do
    CODES["f" .. number] = Keyboard["F" .. number]
end

-- The keys with a longer name that are characters too: their charCode is the same as the code.
local CONTROL_CHARACTERS = {
    ["return"] = true, kpenter = true, backspace = true, tab = true, escape = true, space = true,
}

-- KeyboardEvent.keyCode, nil for a key that Flash does not know.
function KeyCodes.of(key)
    return CODES[key]
end

-- KeyboardEvent.charCode, 0 for a key that is no character. It only knows the capital letters:
-- what shift does to the others depends on the keyboard.
function KeyCodes.characterOf(key, isShift)
    if #key == 1 then
        return isShift and key:upper():byte() or key:byte()
    end
    return CONTROL_CHARACTERS[key] and CODES[key] or 0
end

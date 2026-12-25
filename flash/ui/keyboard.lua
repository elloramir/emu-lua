-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.ui.Keyboard: the keys by their codes, the ones KeyboardEvent.keyCode has. From a key of
-- LÖVE to its code, see player/input/keycodes.lua.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/ui/Keyboard.html
local statics = {
    BACKSPACE = 8, TAB = 9, ENTER = 13, SHIFT = 16, CONTROL = 17, ALTERNATE = 18, CAPS_LOCK = 20,
    ESCAPE = 27, SPACE = 32, PAGE_UP = 33, PAGE_DOWN = 34, END = 35, HOME = 36, LEFT = 37,
    UP = 38, RIGHT = 39, DOWN = 40, INSERT = 45, DELETE = 46, NUMPAD = 21, COMMAND = 15,
    NUMPAD_MULTIPLY = 106, NUMPAD_ADD = 107, NUMPAD_ENTER = 108, NUMPAD_SUBTRACT = 109,
    NUMPAD_DECIMAL = 110, NUMPAD_DIVIDE = 111, SEMICOLON = 186, EQUAL = 187, COMMA = 188,
    MINUS = 189, PERIOD = 190, SLASH = 191, BACKQUOTE = 192, LEFTBRACKET = 219, BACKSLASH = 220,
    RIGHTBRACKET = 221, QUOTE = 222,
}
for digit = 0, 9 do
    statics["NUMBER_" .. digit] = 48 + digit
    statics["NUMPAD_" .. digit] = 96 + digit
end
for code = 65, 90 do
    statics[string.char(code)] = code
end
for number = 1, 15 do
    statics["F" .. number] = 111 + number
end

local staticGetters = {}

function statics.isAccessible()
    return true
end

function staticGetters.capsLock()
    -- LÖVE 11 can not tell
    if not love.keyboard.isModifierActive then
        return false
    end
    return love.keyboard.isModifierActive("capslock")
end

function staticGetters.numLock()
    return true
end

function staticGetters.hasVirtualKeyboard()
    return false
end

Bridge.Keyboard = {
    statics = statics,
    staticGetters = staticGetters,
}

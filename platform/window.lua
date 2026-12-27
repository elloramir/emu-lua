-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The window: its size, what it asks of the desktop, and what happens in it.
Window = {}

-- kind of an event -> the function of `handlers` that is told of it (see Window.poll)
local HANDLERS = {
    [Native.EMU_EVENT_MOUSE_MOVE] = "mouseMoved",
    [Native.EMU_EVENT_MOUSE_DOWN] = "mousePressed",
    [Native.EMU_EVENT_MOUSE_UP] = "mouseReleased",
    [Native.EMU_EVENT_WHEEL] = "wheelMoved",
    [Native.EMU_EVENT_KEY_DOWN] = "keyPressed",
    [Native.EMU_EVENT_KEY_UP] = "keyReleased",
    [Native.EMU_EVENT_TEXT] = "textTyped",
    [Native.EMU_EVENT_DROP] = "fileDropped",
}
local CURSORS = {
    arrow = Native.EMU_CURSOR_ARROW,
    hand = Native.EMU_CURSOR_HAND,
    ibeam = Native.EMU_CURSOR_IBEAM,
}

local event = ffi.new("emu_event")
local desktop = ffi.new("int[2]")
local held = {} -- name of a key -> true
local captures = {} -- functions that wait for the picture of the window

local argumentsOf

-- Seconds between the last two frames.
Window.frameTime = 0

-- Calls a function of `handlers` for each thing that happened since the last time:
--   mouseMoved(x, y)                       in pixels of the window
--   mousePressed(x, y, button, presses)    `button` is 1 for left, 2 for right and 3 for middle,
--                                          and `presses` counts the clicks in a row
--   mouseReleased(x, y, button, presses)   the same
--   wheelMoved(x, y)                       in notches, up is more
--   keyPressed(key), keyReleased(key)      what the key writes, or its name: see KEY_NAMES in
--                                          native/emu_window.c. A key that is held is pressed again
--                                          and again
--   textTyped(text)
--   fileDropped(path)
function Window.poll(handlers)
    while Native.emu_next_event(event) ~= 0 do
        local name = HANDLERS[event.kind]
        handlers[name](argumentsOf(name))
    end
end

-- Whether any of these keys is held.
function Window.isDown(...)
    for i = 1, select("#", ...) do
        if held[(select(i, ...))] then
            return true
        end
    end
    return false
end

function Window.size()
    return Native.emu_window_width(), Native.emu_window_height()
end

-- Of the main monitor.
function Window.desktopSize()
    Native.emu_desktop_size(desktop, desktop + 1)
    return desktop[0], desktop[1]
end

function Window.maximize()
    Native.emu_window_maximize()
end

function Window.isFullscreen()
    return Native.emu_window_is_fullscreen() ~= 0
end

function Window.setFullscreen(isFullscreen)
    Native.emu_window_set_fullscreen(isFullscreen and 1 or 0)
end

-- Whether each frame waits for the monitor.
function Window.setVsync(isOn)
    Native.emu_window_set_vsync(isOn and 1 or 0)
end

-- `file` is what an .ico has, with a PNG of each size.
function Window.setIcon(file)
    Native.emu_window_set_icon(file, #file)
end

-- "arrow", "hand" or "ibeam".
function Window.setCursor(name)
    Native.emu_window_set_cursor(CURSORS[name])
end

function Window.showCursor(isShown)
    Native.emu_window_show_cursor(isShown and 1 or 0)
end

-- Calls fn(pixels) with the picture of the window at the end of this frame.
function Window.capture(fn)
    captures[#captures + 1] = fn
end

-- For who draws the frame, when all of it is drawn.
function Window.answerCaptures()
    if #captures == 0 then
        return
    end
    local list = captures
    captures = {}
    local pixels = Pixels(Window.size())
    Native.emu_window_read(pixels.bytes)
    for _, fn in ipairs(list) do
        fn(pixels)
    end
end

-- What the last event has for its handler. For a key, also keeps whether it is held.
function argumentsOf(name)
    if name == "keyPressed" or name == "keyReleased" then
        local key = ffi.string(event.text)
        held[key] = name == "keyPressed" or nil
        return key
    elseif name == "textTyped" then
        return ffi.string(event.text)
    elseif name == "fileDropped" then
        return ffi.string(Native.emu_dropped_file())
    end
    return event.x, event.y, event.button, event.presses
end

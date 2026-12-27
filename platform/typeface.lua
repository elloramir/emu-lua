-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The letters of the menus. Those of the movies are shapes (player/text/fontface.lua).
Typeface = Object:extend()

local FILE = "player/ui/vera.ttf"

local default

-- `size` is in pixels.
function Typeface:new(size)
    local text = assert(Files.read(FILE))
    self.handle = Native.emu_font_new(text, #text, size)
    assert(self.handle ~= nil, "could not read " .. FILE)
end

-- The one that Draw starts with.
function Typeface.default()
    default = default or Typeface(12)
    return default
end

-- Of a line.
function Typeface:height()
    return Native.emu_font_height(self.handle)
end

-- Of the widest line of a text.
function Typeface:width(text)
    return Native.emu_font_width(self.handle, text, #text)
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A picture that the card has. A Canvas is one that can be drawn to (see Draw.setCanvas).
-- Textures are smooth when they are drawn bigger or smaller, but for the ones of floats.
Texture = Object:extend()

local COLORS, FLOATS, STENCIL = ("c"):byte(), ("f"):byte(), ("s"):byte()

local take

-- With the pixels of a Pixels. The colors are drawn as they are there.
function Texture:new(pixels)
    self.width, self.height = pixels.width, pixels.height
    self.handle = take(Native.emu_texture_new(COLORS, self.width, self.height, pixels.bytes))
end

-- Of numbers and not colors, four in each pixel. `floats` is a float *.
function Texture.ofFloats(width, height, floats)
    local texture = setmetatable({}, Texture)
    texture.width, texture.height = width, height
    texture.handle = take(Native.emu_texture_new(FLOATS, width, height, floats))
    return texture
end

-- Changes the first `rows` rows, all of them when nil. `values` is a pointer to what they get.
function Texture:write(values, rows)
    Native.emu_texture_write(self.handle, values, rows or self.height)
end

function Texture:size()
    return self.width, self.height
end

function Texture:release()
    if self.handle then
        Native.emu_texture_free(ffi.gc(self.handle, nil))
        self.handle = nil
    end
end

Canvas = Texture:extend()

-- Transparent. `options`, all optional:
--   samples     of the antialiasing
--   layers      makes it an array of so many
--   isStencil   it is only a stencil, to be set together with another canvas
function Canvas:new(width, height, options)
    options = options or {}
    self.width, self.height = width, height
    self.samples = options.samples or 0
    self.handle = take(Native.emu_canvas_new(options.isStencil and STENCIL or COLORS,
        width, height, options.layers or 0, self.samples))
end

-- What was drawn in it, as Pixels.
function Canvas:read()
    local pixels = Pixels(self.width, self.height)
    Native.emu_canvas_read(self.handle, pixels.bytes)
    return pixels
end

-- Puts in the layer `layer` (from 1) what the same one of `other` has. Both are arrays.
function Canvas:copyLayer(other, layer)
    Native.emu_canvas_copy_layer(other.handle, self.handle, layer - 1)
end

function take(handle)
    if handle == nil then
        error(ffi.string(Native.emu_error()), 3)
    end
    return ffi.gc(handle, Native.emu_texture_free)
end

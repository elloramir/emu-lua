-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A picture in memory: rows of red, green, blue and alpha, a byte each, the top one first. Who
-- draws with it makes a Texture of it. The colors of `get` and `set` go from 0 to 1.
--   width, height   in pixels
--   bytes           a uint8_t *, good while the Pixels are
Pixels = Object:extend()

local CHANNELS = 4

local toByte

-- `block` has the pixels already, nil for all of them transparent.
function Pixels:new(width, height, block)
    self.width, self.height = width, height
    self.block = block or Block.new(width * height * CHANNELS)
    self.bytes = self.block.bytes
end

-- From the bytes of a JPEG, PNG, GIF, BMP or TGA. An error when they can not be read.
function Pixels.decode(text)
    local width, height = ffi.new("int[1]"), ffi.new("int[1]")
    local block = Block.take(Native.emu_picture_decode(text, #text, width, height))
    return Pixels(width[0], height[0], block)
end

function Pixels:get(x, y)
    local at = (y * self.width + x) * CHANNELS
    local bytes = self.bytes
    return bytes[at] / 255, bytes[at + 1] / 255, bytes[at + 2] / 255, bytes[at + 3] / 255
end

function Pixels:set(x, y, r, g, b, a)
    local at = (y * self.width + x) * CHANNELS
    local bytes = self.bytes
    bytes[at], bytes[at + 1] = toByte(r), toByte(g)
    bytes[at + 2], bytes[at + 3] = toByte(b), toByte(a)
end

-- Changes each pixel of a rectangle, the part of it that is in the picture, to what
-- fn(x, y, r, g, b, a) answers.
function Pixels:map(fn, x, y, width, height)
    local right = math.min(self.width, x + width) - 1
    local bottom = math.min(self.height, y + height) - 1
    for row = math.max(0, y), bottom do
        for column = math.max(0, x), right do
            self:set(column, row, fn(column, row, self:get(column, row)))
        end
    end
end

-- The bytes of a PNG.
function Pixels:toPng()
    local block = Block.take(Native.emu_picture_encode_png(self.bytes, self.width, self.height))
    local text = block:text()
    block:release()
    return text
end

function Pixels:release()
    self.block:release()
    self.block, self.bytes = nil, nil
end

function toByte(value)
    return math.floor(math.max(0, math.min(1, value)) * 255 + 0.5)
end

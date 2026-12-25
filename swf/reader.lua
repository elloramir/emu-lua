-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Sequential reader for the SWF binary format: little-endian numbers, and bit fields that start
-- at the most significant bit. Reading a byte drops what is left of the current bit field, as the
-- format asks. Positions are 1-based, and distances are converted from twips to pixels.
-- Reference: SWF File Format Specification 19, chapter 1, "Basic Data Types"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
Reader = Object:extend()

Reader.TWIPS = 20 -- in a pixel

-- what a number in fixed point is divided by: half of its bits are after the point
local FIXED8  = 2 ^ 8  -- 8.8
local FIXED16 = 2 ^ 16 -- 16.16

-- in a tag header, the length that says the real one follows in 32 bits
local LONG_TAG = 63

function Reader:new(data, pos)
    self.data = data
    self.pos = pos or 1
    self.bitbuf = 0   -- the byte the bit field is in
    self.bitcount = 0 -- how many bits of it are still to be read
end

-- Drops the rest of the current byte, so that the next bit field starts at a byte. Only needed
-- between two bit fields: reading or skipping bytes does it, and so do rect, matrix and cxform.
function Reader:align()
    self.bitcount = 0
end

function Reader:skip(count)
    self.bitcount = 0
    self.pos = self.pos + count
end

function Reader:bits(n)
    local value = 0
    while n > 0 do
        if self.bitcount == 0 then
            self.bitbuf = self.data:byte(self.pos)
            self.pos = self.pos + 1
            self.bitcount = 8
        end

        -- take as many bits as this byte still has
        local take = math.min(n, self.bitcount)
        local shift = self.bitcount - take
        local chunk = bit.band(bit.rshift(self.bitbuf, shift), 2 ^ take - 1)

        value = value * 2 ^ take + chunk
        self.bitcount = shift
        n = n - take
    end
    return value
end

-- The same, in two's complement.
function Reader:sbits(n)
    local value = self:bits(n)
    if n > 0 and value >= 2 ^ (n - 1) then
        value = value - 2 ^ n
    end
    return value
end

-- A signed distance of `n` bits, in pixels.
function Reader:distance(n)
    return self:sbits(n) / Reader.TWIPS
end

function Reader:flag()
    return self:bits(1) == 1
end

function Reader:u8()
    self.bitcount = 0
    local value = self.data:byte(self.pos)
    self.pos = self.pos + 1
    return value
end

function Reader:u16()
    local low, high = self:u8(), self:u8()
    return low + high * 256
end

function Reader:s16()
    local value = self:u16()
    if value >= 2 ^ 15 then
        value = value - 2 ^ 16
    end
    return value
end

function Reader:u32()
    local low, high = self:u16(), self:u16()
    return low + high * 65536
end

-- IEEE 754 single precision: 1 bit of sign, 8 of exponent, 23 of mantissa.
function Reader:float()
    local raw = self:u32()
    local exponent = math.floor(raw / 2 ^ 23) % 256
    local mantissa = raw % 2 ^ 23
    local sign = 1
    if raw >= 2 ^ 31 then
        sign = -1
    end

    -- exponent 0 holds the subnormals, 255 the infinities and nan
    if exponent == 0 then
        return sign * mantissa * 2 ^ -149
    end
    if exponent == 255 then
        if mantissa == 0 then
            return sign * math.huge
        end
        return 0 / 0
    end
    return sign * (1 + mantissa / 2 ^ 23) * 2 ^ (exponent - 127)
end

-- Fixed point of 8.8 and of 16.16 bits; those with a `u` have no sign.
function Reader:fixed8()
    return self:s16() / FIXED8
end

function Reader:ufixed8()
    return self:u16() / FIXED8
end

function Reader:fixed16()
    local value = self:u32()
    if value >= 2 ^ 31 then
        value = value - 2 ^ 32
    end
    return value / FIXED16
end

function Reader:ufixed16()
    return self:u32() / FIXED16
end

-- Ends in a zero byte.
function Reader:string()
    local stop = self.data:find("\0", self.pos, true)
    local text = self.data:sub(self.pos, stop - 1)
    self.pos = stop + 1
    return text
end

-- { r, g, b, a }, each from 0 to 1. Without alpha in the file, it is opaque.
function Reader:color(hasAlpha)
    local r, g, b, a = self:u8(), self:u8(), self:u8(), 255
    if hasAlpha then
        a = self:u8()
    end
    return { r / 255, g / 255, b / 255, a / 255 }
end

-- { xmin, ymin, xmax, ymax } in pixels. The file has both x before both y.
function Reader:rect()
    local n = self:bits(5) -- how many bits each number has
    local x0, x1 = self:distance(n), self:distance(n)
    local y0, y1 = self:distance(n), self:distance(n)
    self:align()
    return { x0, y0, x1, y1 }
end

-- x' = a*x + c*y + tx ; y' = b*x + d*y + ty
function Reader:matrix()
    local m = { a = 1, b = 0, c = 0, d = 1, tx = 0, ty = 0 }

    -- scale and rotation are optional, in 16.16 fixed point
    if self:flag() then
        local n = self:bits(5)
        m.a, m.d = self:sbits(n) / FIXED16, self:sbits(n) / FIXED16
    end
    if self:flag() then
        local n = self:bits(5)
        m.b, m.c = self:sbits(n) / FIXED16, self:sbits(n) / FIXED16
    end

    local n = self:bits(5)
    m.tx, m.ty = self:distance(n), self:distance(n)
    self:align()
    return m
end

-- Color transform with alpha: { mr, mg, mb, ma, ar, ag, ab, aa } (multiply, then add).
function Reader:cxform()
    local hasAdd, hasMultiply = self:flag(), self:flag()
    local n = self:bits(4)
    local colorTransform = { 1, 1, 1, 1, 0, 0, 0, 0 }

    -- the file has the multipliers first, whatever the order of the flags
    if hasMultiply then
        for i = 1, 4 do
            colorTransform[i] = self:sbits(n) / FIXED8
        end
    end
    if hasAdd then
        for i = 5, 8 do
            colorTransform[i] = self:sbits(n) / 255
        end
    end

    self:align()
    return colorTransform
end

-- The type of a tag and the length of its data, which starts where this leaves the reader.
function Reader:tagHeader()
    local header = self:u16() -- 10 bits of type and 6 of length
    local tagType, length = math.floor(header / 64), header % 64
    if length == LONG_TAG then
        length = self:u32()
    end
    return tagType, length
end

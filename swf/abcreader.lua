-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Sequential reader for the ActionScript bytecode, whose numbers have a variable length: 7 bits a
-- byte, the lowest ones first, and the high bit tells that another byte follows. The rest of the
-- SWF is read by swf/reader.lua. Positions are 1-based.
-- Reference: AVM2 Overview, section 4.1, "Primitive data types"
-- https://web.archive.org/web/2020/https://www.adobe.com/content/dam/acom/en/devnet/pdf/avm2overview.pdf
--
-- The bytes are read through a pointer: a big file has millions of these numbers, and going
-- through string.byte for each takes twice the time.
AbcReader = Object:extend()

-- A number ends after 5 bytes even when the last one says that another follows.
local U30_LIMIT = 2 ^ 35 -- 5 bytes of 7 bits

local band = bit.band

-- eight bytes, and the same memory seen as a double
local doubleBytes = ffi.new("uint8_t[8]")
local doubleValue = ffi.cast("double *", doubleBytes)

function AbcReader:new(bytes, pos)
    self.bytes = bytes -- kept: the pointer does not hold the string
    self.data = ffi.cast("const uint8_t *", bytes) - 1 -- so that data[1] is the first byte
    self.pos = pos
end

function AbcReader:u8()
    local pos = self.pos
    self.pos = pos + 1
    return self.data[pos]
end

-- Most numbers of the format are this one, up to 5 bytes long.
function AbcReader:u30()
    local data, pos = self.data, self.pos
    local byte = data[pos]
    if byte < 0x80 then
        self.pos = pos + 1
        return byte
    end

    local result, scale = band(byte, 0x7f), 0x80
    repeat
        pos = pos + 1
        byte = data[pos]
        result = result + band(byte, 0x7f) * scale
        scale = scale * 0x80
    until byte < 0x80 or scale >= U30_LIMIT
    self.pos = pos + 1
    return result
end

function AbcReader:u32()
    return self:u30() % 0x100000000
end

function AbcReader:s32()
    local value = self:u32()
    if value >= 0x80000000 then
        value = value - 0x100000000
    end
    return value
end

function AbcReader:double()
    ffi.copy(doubleBytes, self.data + self.pos, 8)
    self.pos = self.pos + 8
    return doubleValue[0]
end

function AbcReader:string()
    local length = self:u30()
    local text = self.bytes:sub(self.pos, self.pos + length - 1)
    self.pos = self.pos + length
    return text
end

-- Steps over `count` numbers.
function AbcReader:skipU30(count)
    for _ = 1, count do
        self:u30()
    end
end

-- Steps over a list of numbers with its count in front.
function AbcReader:skipList()
    self:skipU30(self:u30())
end

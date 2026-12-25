-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Bytes that grow, with a place where the next ones are read and written: what a ByteArray and the
-- two ends of a Socket are made of.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/utils/ByteArray.html
ByteBuffer = Object:extend()

local MIN_CAPACITY = 256 -- bytes

-- A real number and its bytes, in the order of this machine: the lowest first.
local number = ffi.new("union { uint8_t bytes[8]; float f; double d; }")

local reserve

function ByteBuffer:new(text)
    self.bytes = nil -- a C array of `capacity`, of which `length` are in use
    self.capacity = 0
    self.length = 0
    self.position = 0 -- of the next byte, from 0
    self.isLittle = false -- the lowest byte of a number is the first
    if text then
        self:write(text)
        self.position = 0
    end
end

-- Writes over what is there, and past the end.
function ByteBuffer:write(text)
    local size = #text
    reserve(self, self.position + size)
    ffi.copy(self.bytes + self.position, text, size)
    self.position = self.position + size
    self.length = math.max(self.length, self.position)
end

-- `count` bytes, or nil when there are not as many.
function ByteBuffer:read(count)
    if count < 0 or self.position + count > self.length then
        return nil
    end
    if count == 0 then
        return ""
    end
    local text = ffi.string(self.bytes + self.position, count)
    self.position = self.position + count
    return text
end

-- An unsigned number of `size` bytes, or nil.
function ByteBuffer:readUnsigned(size)
    if self.position + size > self.length then
        return nil
    end
    local value = 0
    for i = 0, size - 1 do
        local at = self.isLittle and size - 1 - i or i
        value = value * 256 + self.bytes[self.position + at]
    end
    self.position = self.position + size
    return value
end

-- The same, where the highest bit is the sign.
function ByteBuffer:readSigned(size)
    local value = self:readUnsigned(size)
    local limit = 2 ^ (size * 8 - 1)
    if value and value >= limit then
        return value - limit * 2
    end
    return value
end

function ByteBuffer:writeUnsigned(value, size)
    value = value % 2 ^ (size * 8)
    reserve(self, self.position + size)
    for i = 0, size - 1 do
        local at = self.isLittle and i or size - 1 - i
        self.bytes[self.position + at] = value % 256
        value = math.floor(value / 256)
    end
    self.position = self.position + size
    self.length = math.max(self.length, self.position)
end

-- A float (4 bytes) or a double (8).
function ByteBuffer:readReal(size)
    local text = self:read(size)
    if not text then
        return nil
    end
    for i = 0, size - 1 do
        number.bytes[self.isLittle and i or size - 1 - i] = text:byte(i + 1)
    end
    return size == 4 and number.f or number.d
end

function ByteBuffer:writeReal(value, size)
    if size == 4 then
        number.f = value
    else
        number.d = value
    end
    reserve(self, self.position + size)
    for i = 0, size - 1 do
        self.bytes[self.position + i] = number.bytes[self.isLittle and i or size - 1 - i]
    end
    self.position = self.position + size
    self.length = math.max(self.length, self.position)
end

-- What it grows by is zeros.
function ByteBuffer:setLength(length)
    reserve(self, length)
    if length > self.length then
        ffi.fill(self.bytes + self.length, length - self.length)
    end
    self.length = length
    self.position = math.min(self.position, length)
end

-- A byte, from 0; nil past the end.
function ByteBuffer:get(index)
    if index < 0 or index >= self.length then
        return nil
    end
    return self.bytes[index]
end

-- Past the end, it grows.
function ByteBuffer:set(index, value)
    if index >= self.length then
        self:setLength(index + 1)
    end
    self.bytes[index] = value % 256
end

-- All of it, wherever the position is.
function ByteBuffer:text()
    if self.length == 0 then
        return ""
    end
    return ffi.string(self.bytes, self.length)
end

-- Forgets what was read.
function ByteBuffer:compact()
    if self.position == 0 then
        return
    end
    local rest = self.length - self.position
    if rest > 0 then
        -- by a copy: the two places can overlap
        ffi.copy(self.bytes, ffi.string(self.bytes + self.position, rest), rest)
    end
    self.length, self.position = rest, 0
end

-- Makes room for `size` bytes, keeping what is there. It at least doubles, so adding one by one is
-- cheap.
function reserve(buffer, size)
    if size <= buffer.capacity then
        return
    end
    local capacity = math.max(MIN_CAPACITY, buffer.capacity * 2, size)
    local grown = ffi.new("uint8_t[?]", capacity)
    if buffer.bytes then
        ffi.copy(grown, buffer.bytes, buffer.length)
    end
    buffer.bytes, buffer.capacity = grown, capacity
end

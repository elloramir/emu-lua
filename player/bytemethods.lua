-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The reads and writes that flash.utils.ByteArray and flash.net.Socket have in common, which
-- ByteMethods.addTo puts in the tables of each. The bytes are in a ByteBuffer
-- (player/bytebuffer.lua) in `__buffer`; a socket writes to another one, in `__outbox`.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/utils/IDataInput.html
ByteMethods = {}

local rawget, rawset = rawget, rawset
local NULL = AVMValues.NULL

-- a pattern: the mark that some text files start with, U+FEFF in UTF-8
local LEADING_BYTE_ORDER_MARK = "^\239\187\191"

local methods, getters, setters = {}, {}, {}

local input, output, checked, reader, writer, copyOf, copyInto

-- Puts what is here in the tables of a class.
function ByteMethods.addTo(classMethods, classGetters, classSetters)
    copyInto(classMethods, methods)
    copyInto(classGetters, getters)
    copyInto(classSetters, setters)
end

-- `text` without the byte order mark it may start with.
function ByteMethods.withoutMark(text)
    return (text:gsub(LEADING_BYTE_ORDER_MARK, ""))
end

function getters.bytesAvailable(this)
    return input(this).length - input(this).position
end

function getters.endian(this)
    return input(this).isLittle and "littleEndian" or "bigEndian"
end

function setters.endian(this, value)
    input(this).isLittle = value == "littleEndian"
    output(this).isLittle = value == "littleEndian"
end

-- Reading. The numbers are at the end of the file.

function methods.readBoolean(this)
    return checked(input(this):readUnsigned(1)) ~= 0
end

-- As far as the first zero, without the mark some files start with.
function methods.readUTFBytes(this, count)
    local text = checked(input(this):read(count))
    return ByteMethods.withoutMark(text:match("^[^%z]*"))
end

-- The name of the character set is ignored: the bytes are taken as UTF-8.
function methods.readMultiByte(this, count)
    return checked(input(this):read(count))
end

-- A text with its size before it, in two bytes.
function methods.readUTF(this)
    local size = checked(input(this):readUnsigned(2))
    return checked(input(this):read(size))
end

-- Puts `count` bytes (0 for all that there are) in the ByteArray `target`, from its place `offset`
-- on. The position of `target` stays where it was.
function methods.readBytes(this, target, offset, count)
    local source = input(this)
    if count == nil or count == 0 then
        count = source.length - source.position
    end
    local bytes = checked(source:read(count))

    local buffer = rawget(target, "__buffer")
    local position = buffer.position
    buffer.position = offset or 0
    if buffer.position > buffer.length then
        -- zeros up to there
        buffer:setLength(offset)
        buffer.position = offset
    end
    buffer:write(bytes)
    buffer.position = position
end

-- Objects go in and out only to be copied: the bytes have one byte in the place of the object, and
-- the copy is in `__object`.
function methods.readObject(this)
    input(this):readUnsigned(1)
    return copyOf(rawget(this, "__object"), {})
end

-- Writing.

function methods.writeObject(this, value)
    rawset(this, "__object", copyOf(value, {}))
    output(this):writeUnsigned(1, 1)
end

function methods.writeBoolean(this, value)
    output(this):writeUnsigned(AVMValues.truthy(value) and 1 or 0, 1)
end

function methods.writeFloat(this, value)
    output(this):writeReal(value, 4)
end

function methods.writeDouble(this, value)
    output(this):writeReal(value, 8)
end

function methods.writeUTFBytes(this, text)
    output(this):write(text)
end

function methods.writeMultiByte(this, text)
    output(this):write(text)
end

function methods.writeUTF(this, text)
    output(this):writeUnsigned(#text, 2)
    output(this):write(text)
end

-- `count` bytes (0 for all) of the ByteArray `source`, from its place `offset` on.
function methods.writeBytes(this, source, offset, count)
    local buffer = rawget(source, "__buffer")
    offset = offset or 0
    if count == nil or count == 0 then
        count = buffer.length - offset
    end
    output(this):write(buffer:text():sub(offset + 1, offset + count))
end

function input(this)
    return rawget(this, "__buffer")
end

function output(this)
    return rawget(this, "__outbox") or rawget(this, "__buffer")
end

-- What was read; a ByteBuffer gives nil when there are not enough bytes.
function checked(value)
    if value == nil then
        AVMRuntime.throw("EOFError", 2030, "End of file was encountered.")
    end
    return value
end

-- A method that reads a number of `size` bytes with the method `name` of the ByteBuffer.
function reader(name, size)
    return function(this)
        local buffer = input(this)
        return checked(buffer[name](buffer, size))
    end
end

-- The same bytes serve for a number with or without a sign.
function writer(size)
    return function(this, value)
        output(this):writeUnsigned(AVMValues.int(value), size)
    end
end

-- As far as plain objects and arrays go. `copies` has what was copied already: an object can be
-- inside itself.
function copyOf(value, copies)
    if type(value) ~= "table" or value == NULL or not getmetatable(value) then
        return value
    end
    if copies[value] then
        return copies[value]
    end
    local copy = setmetatable({}, getmetatable(value))
    copies[value] = copy
    for key, item in next, value do
        rawset(copy, key, copyOf(item, copies))
    end
    return copy
end

function copyInto(target, source)
    for name, member in pairs(source) do
        target[name] = member
    end
end

methods.readByte = reader("readSigned", 1)
methods.readShort = reader("readSigned", 2)
methods.readInt = reader("readSigned", 4)
methods.readUnsignedByte = reader("readUnsigned", 1)
methods.readUnsignedShort = reader("readUnsigned", 2)
methods.readUnsignedInt = reader("readUnsigned", 4)
methods.readFloat = reader("readReal", 4)
methods.readDouble = reader("readReal", 8)

methods.writeByte = writer(1)
methods.writeShort = writer(2)
methods.writeInt = writer(4)
methods.writeUnsignedInt = writer(4)

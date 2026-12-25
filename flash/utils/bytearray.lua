-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.utils.ByteArray: the reads and writes of player/bytemethods.lua, and what only
-- an array has: a length and a position that can be set, bytes[i], and compression.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/utils/ByteArray.html
ByteArray = {}

local rawget, rawset = rawget, rawset

local utils = AVMNatives.package("flash.utils")

local methods, getters, setters = {}, {}, {}
ByteMethods.addTo(methods, getters, setters)

local allocate, getAt, setAt, containerOf, throwUnreadable

-- A ByteArray for a script, with the bytes of the Lua string `text`.
function ByteArray.of(text)
    local array = AVMClass.construct(utils.ByteArray)
    rawset(array, "__buffer", ByteBuffer(text))
    return array
end

function allocate(this)
    rawset(this, "__buffer", ByteBuffer())
end

-- bytes[i], see AVMRuntime.getIndex and setIndex
function getAt(this, index)
    return rawget(this, "__buffer"):get(index)
end

function setAt(this, index, value)
    rawget(this, "__buffer"):set(index, AVMValues.int(value))
end

function getters.length(this)
    return rawget(this, "__buffer").length
end

function setters.length(this, value)
    rawget(this, "__buffer"):setLength(AVMValues.uint(value))
end

function getters.position(this)
    return rawget(this, "__buffer").position
end

function setters.position(this, value)
    rawget(this, "__buffer").position = AVMValues.uint(value)
end

function methods.clear(this)
    local buffer = rawget(this, "__buffer")
    buffer.length, buffer.position = 0, 0
end

function methods.toString(this)
    return rawget(this, "__buffer"):text()
end

-- `algorithm` is one of CompressionAlgorithm, zlib without it. After it, reading starts at the
-- first byte.
function methods.uncompress(this, algorithm)
    if algorithm == "lzma" then
        throwUnreadable() -- LÖVE does not have it
    end
    local packed = rawget(this, "__buffer"):text()
    local isRead, plain = pcall(love.data.decompress, "string", containerOf(algorithm), packed)
    if not isRead then
        throwUnreadable()
    end
    rawset(this, "__buffer", ByteBuffer(plain))
end

-- After it, the position is at the end.
function methods.compress(this, algorithm)
    local plain = rawget(this, "__buffer"):text()
    local packed = love.data.compress("string", containerOf(algorithm), plain)
    local buffer = ByteBuffer(packed)
    buffer.position = #packed
    rawset(this, "__buffer", buffer)
end

function methods.inflate(this)
    methods.uncompress(this, "deflate")
end

function methods.deflate(this)
    methods.compress(this, "deflate")
end

-- What LÖVE calls the format of an algorithm. It has no lzma: `compress` makes zlib of it.
function containerOf(algorithm)
    return algorithm == "deflate" and "deflate" or "zlib"
end

function throwUnreadable()
    AVMRuntime.throw("IOError", 2058, "There was an error decompressing the data.")
end

Bridge.ByteArray = {
    allocate = allocate,
    getAt = getAt,
    setAt = setAt,
    slots = { objectEncoding = { "uint", 3 }, shareable = { "Boolean", false } },
    methods = methods,
    getters = getters,
    setters = setters,
}

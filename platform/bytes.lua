-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Compression and digests. The formats are "zlib", "deflate" and "lz4", and what is given can be a
-- text or a Block. Data that is damaged raises an error.
Bytes = {}

local FORMATS = { zlib = ("z"):byte(), deflate = ("d"):byte(), lz4 = ("l"):byte() }
local MD5_SIZE, SHA1_SIZE = 16, 20 -- bytes

local textOf, contentOf, hexOf

function Bytes.compress(format, data)
    local pointer, size = contentOf(data)
    return Block.take(Native.emu_compress(FORMATS[format], pointer, size))
end

-- `expected` is the size of what comes out, for who knows it: it is faster.
function Bytes.decompress(format, data, expected)
    local pointer, size = contentOf(data)
    return Block.take(Native.emu_decompress(FORMATS[format], pointer, size, expected or 0))
end

-- The same two, answering a text.
function Bytes.compressText(format, data)
    return textOf(Bytes.compress(format, data))
end

function Bytes.decompressText(format, data, expected)
    return textOf(Bytes.decompress(format, data, expected))
end

-- The digests are texts of hexadecimal digits.
function Bytes.md5(data)
    local digest = ffi.new("uint8_t[?]", MD5_SIZE)
    local pointer, size = contentOf(data)
    Native.emu_md5(pointer, size, digest)
    return hexOf(digest, MD5_SIZE)
end

function Bytes.sha1(data)
    local digest = ffi.new("uint8_t[?]", SHA1_SIZE)
    local pointer, size = contentOf(data)
    Native.emu_sha1(pointer, size, digest)
    return hexOf(digest, SHA1_SIZE)
end

-- The bytes of a Block as a text. The Block is let go of.
function textOf(block)
    local text = block:text()
    block:release()
    return text
end

-- Where the bytes of a text or of a Block are, and how many.
function contentOf(data)
    if type(data) == "string" then
        return data, #data
    end
    return data.bytes, data.size
end

function hexOf(digest, size)
    local digits = {}
    for i = 0, size - 1 do
        digits[i + 1] = ("%02x"):format(digest[i])
    end
    return table.concat(digits)
end

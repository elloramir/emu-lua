-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Decompression of a SWF file. It is apart from swf/file.lua because the worker threads run it too.
-- Reference: SWF File Format Specification 19, chapter 2, "The SWF header"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
Inflate = {}

local HEADER_SIZE = 8 -- signature, version and length: never compressed

-- The first three bytes of a file. "ZWS", compressed with LZMA, is not read.
local UNCOMPRESSED = "FWS"
local ZLIB         = "CWS"

-- What follows the header of a swf, decompressed. Nil for a signature that is not read.
function Inflate.body(bytes)
    local signature = bytes:sub(1, 3)
    if signature ~= UNCOMPRESSED and signature ~= ZLIB then
        return nil
    end

    local body = bytes:sub(HEADER_SIZE + 1)
    if signature == ZLIB then
        return love.data.decompress("string", "zlib", body)
    end
    return body
end

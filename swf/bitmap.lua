-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The images stored in a swf: JPEG ones (DefineBitsJPEG2, 3 and 4, the last two with an alpha
-- channel apart) and lossless ones (DefineBitsLossless and 2: a zlib-compressed palette or true
-- color, the second with alpha). They become love Images, so this only runs on the main thread.
-- Reference: SWF File Format Specification 19, chapter 8, "Bitmaps"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
SwfBitmap = {}

local DEFINE_LOSSLESS  = 20
local DEFINE_JPEG2     = 21
local DEFINE_LOSSLESS2 = 36
local DEFINE_JPEG4     = 90

-- lossless formats
local PALETTE = 3 -- 8-bit indices
local RGB15   = 4
local RGB32   = 5 -- XRGB, or ARGB with alpha

-- old encoders put an extra end-of-image and start-of-image marker in front
local EXTRA_MARKERS = "\255\217\255\216"

local decodeLossless, decodePalette, decodeRgb15, decodeRgb32, writePixel, paddedTo4
local decodeJpeg, writeAlpha, decompress

-- A new love Image from the bytes of a tag, for the caller to release. Nil when it can not be read.
function SwfBitmap.load(bytes, tagType)
    local image
    if tagType == DEFINE_LOSSLESS or tagType == DEFINE_LOSSLESS2 then
        image = decodeLossless(bytes, tagType == DEFINE_LOSSLESS2)
    else
        image = decodeJpeg(bytes, tagType)
    end
    if not image then
        return nil
    end

    local texture = love.graphics.newImage(image)
    texture:setFilter("linear", "linear")
    return texture
end

function decodeLossless(bytes, hasAlpha)
    -- read the header: only a palette has the number of its colors
    local reader = Reader(bytes)
    reader:u16() -- id
    local format = reader:u8()
    local width, height = reader:u16(), reader:u16()
    if width == 0 or height == 0 then
        return nil
    end
    local paletteSize = 0
    if format == PALETTE then
        paletteSize = reader:u8() + 1
    end

    local raw = decompress(bytes:sub(reader.pos))
    if not raw then
        return nil
    end

    -- decode the pixels straight into the memory of the image
    local image = love.image.newImageData(width, height)
    local out = ffi.cast("uint8_t*", image:getFFIPointer())
    local isDecoded = false
    if format == PALETTE then
        isDecoded = decodePalette(raw, out, width, height, paletteSize, hasAlpha)
    elseif format == RGB15 then
        isDecoded = decodeRgb15(raw, out, width, height)
    elseif format == RGB32 then
        isDecoded = decodeRgb32(raw, out, width * height, hasAlpha)
    end
    if not isDecoded then
        return nil
    end
    return image
end

-- This decoder and the two after it write the pixels of `raw` to `out`, and answer false when `raw`
-- is shorter than the image.
--
-- The palette comes first (3 or 4 bytes a color), then a byte for each pixel.
function decodePalette(raw, out, width, height, paletteSize, hasAlpha)
    -- find where the pixels start
    local colorSize = hasAlpha and 4 or 3
    local pixelsAt = paletteSize * colorSize
    local stride = paddedTo4(width)
    if #raw < pixelsAt + stride * height then
        return false
    end

    -- look up the color of each pixel
    local bytes = ffi.cast("const uint8_t*", raw)
    for y = 0, height - 1 do
        for x = 0, width - 1 do
            local color = bytes[pixelsAt + y * stride + x] * colorSize
            local alpha = 255
            if hasAlpha then
                alpha = bytes[color + 3]
            end
            writePixel(out, y * width + x, bytes[color], bytes[color + 1], bytes[color + 2], alpha)
        end
    end
    return true
end

-- Two bytes a pixel, the high one first: 5 bits for each channel.
function decodeRgb15(raw, out, width, height)
    local stride = paddedTo4(width * 2)
    if #raw < stride * height then
        return false
    end

    -- widen each channel from 0-31 to 0-255; the highest bit is not used
    local bytes = ffi.cast("const uint8_t*", raw)
    for y = 0, height - 1 do
        for x = 0, width - 1 do
            local at = y * stride + x * 2
            local value = bytes[at] * 256 + bytes[at + 1]
            local r = math.floor(value / 1024) % 32 * 255 / 31
            local g = math.floor(value / 32) % 32 * 255 / 31
            local b = value % 32 * 255 / 31
            writePixel(out, y * width + x, r, g, b, 255)
        end
    end
    return true
end

-- Four bytes a pixel: alpha (unused without `hasAlpha`), red, green and blue. No row has padding.
function decodeRgb32(raw, out, count, hasAlpha)
    if #raw < count * 4 then
        return false
    end

    local bytes = ffi.cast("const uint8_t*", raw)
    for i = 0, count - 1 do
        local at = i * 4
        local alpha = 255
        if hasAlpha then
            alpha = bytes[at]
        end
        writePixel(out, i, bytes[at + 1], bytes[at + 2], bytes[at + 3], alpha)
    end
    return true
end

-- The file has the colors premultiplied by alpha, and the image wants them straight.
function writePixel(out, index, r, g, b, a)
    if a > 0 and a < 255 then
        r = math.min(255, r * 255 / a)
        g = math.min(255, g * 255 / a)
        b = math.min(255, b * 255 / a)
    end
    local at = index * 4
    out[at], out[at + 1], out[at + 2], out[at + 3] = r, g, b, a
end

-- Rows of pixels are padded to 4 bytes.
function paddedTo4(size)
    return math.floor((size + 3) / 4) * 4
end

function decodeJpeg(bytes, tagType)
    local reader = Reader(bytes)
    reader:u16() -- id

    -- DefineBitsJPEG2 is all image; the others tell its size, and have the alpha after it
    local jpeg, alpha
    if tagType == DEFINE_JPEG2 then
        jpeg = bytes:sub(reader.pos)
    else
        local size = reader:u32()
        if tagType == DEFINE_JPEG4 then
            reader:u16() -- strength of the deblocking filter
        end
        jpeg = bytes:sub(reader.pos, reader.pos + size - 1)
        alpha = bytes:sub(reader.pos + size)
    end

    if jpeg:sub(1, #EXTRA_MARKERS) == EXTRA_MARKERS then
        jpeg = jpeg:sub(#EXTRA_MARKERS + 1)
    end
    local ok, image = pcall(love.image.newImageData, love.data.newByteData(jpeg))
    if not ok then
        return nil
    end

    if alpha and #alpha > 0 then
        writeAlpha(image, alpha)
    end
    return image
end

-- One byte of alpha for each pixel. An image whose alpha can not be read stays opaque.
function writeAlpha(image, compressed)
    local alpha = decompress(compressed)
    local count = image:getWidth() * image:getHeight()
    if not alpha or #alpha < count then
        return
    end

    local pixels = ffi.cast("uint8_t*", image:getFFIPointer())
    for i = 0, count - 1 do
        pixels[i * 4 + 3] = alpha:byte(i + 1)
    end
end

-- Nil when `bytes` are damaged.
function decompress(bytes)
    local ok, raw = pcall(love.data.decompress, "string", "zlib", bytes)
    if not ok then
        return nil
    end
    return raw
end

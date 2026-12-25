-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The embedded fonts of a file (DefineFont, DefineFont2 and 3): where each glyph is, its outline
-- when it is asked for, and, to write any text with it, its name and layout.
-- Reference: SWF File Format Specification 19, chapter 10, "Font tags"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
SwfFont = {}

local DEFINE_FONT = 10

-- How many units of the font make an em, by the type of its tag.
local EM = {
    [10] = 1024,  -- DefineFont
    [48] = 1024,  -- DefineFont2
    [75] = 20480, -- DefineFont3
}

-- flags of DefineFont2 and 3
local HAS_LAYOUT       = 0x80
local HAS_WIDE_OFFSETS = 0x08
local HAS_WIDE_CODES   = 0x04
local IS_ITALIC        = 0x02
local IS_BOLD          = 0x01

local readOldOffsets, readOffsets, readOffset, readCodes

-- The name of the font of a tag, nil for DefineFont, which has none.
function SwfFont.name(bytes, tagType)
    if tagType == DEFINE_FONT then
        return nil
    end
    local reader = Reader(bytes)
    reader:u16() -- id
    reader:u8() -- flags
    reader:u8() -- language
    local length = reader:u8()
    return (bytes:sub(reader.pos, reader.pos + length - 1):gsub("%z", ""))
end

-- Glyph index (from 1) -> character code. Nil for a font without them.
function SwfFont.characters(font)
    if not font.codesAt then
        return nil
    end
    return readCodes(font, Reader(font.bytes, font.codesAt))
end

-- { codes, advances, ascent, descent } of a font that SwfFont.read gave: character code -> glyph
-- index (0-based), and the measures in units of `em`. Nil for a font without them.
function SwfFont.layout(font)
    if not font.codesAt then
        return nil
    end
    local reader = Reader(font.bytes, font.codesAt)
    local codes = {}
    for i, code in ipairs(readCodes(font, reader)) do
        codes[code] = i - 1
    end

    -- the measures come right after the codes
    local ascent, descent = reader:u16(), reader:u16()
    reader:u16() -- leading
    local advances = {}
    for i = 1, #font.offsets do
        advances[i] = reader:s16()
    end
    return { codes = codes, advances = advances, ascent = ascent, descent = descent }
end

-- Whether a font is bold, and whether it is italic. Only for DefineFont2 and 3: in the place of
-- these flags a DefineFont has the first of its offsets, and the answers for one mean nothing.
function SwfFont.style(bytes)
    local flags = bytes:byte(3)
    return bit.band(flags, IS_BOLD) ~= 0, bit.band(flags, IS_ITALIC) ~= 0
end

-- { em, bytes, offsets, glyphs } from the bytes of a tag. False for a font without
-- outlines: a device font, that the system draws.
function SwfFont.read(bytes, tagType)
    local reader = Reader(bytes)
    reader:u16() -- id

    local offsets, codesAt, isWideCodes
    if tagType == DEFINE_FONT then
        offsets = readOldOffsets(reader)
    else
        offsets, codesAt, isWideCodes = readOffsets(reader)
    end
    if not offsets then
        return false
    end
    return {
        em          = EM[tagType] or 1024,
        bytes       = bytes,
        offsets     = offsets,
        glyphs      = {},
        codesAt     = codesAt, -- nil when there is no layout
        isWideCodes = isWideCodes,
    }
end

-- The outline of glyph `index` (0-based), as SwfShape.glyph gives it; nil when there is none. Who
-- wants one finer or coarser than the default sets `font.tolerance` before asking for the first.
function SwfFont.glyph(font, index)
    local outline = font.glyphs[index]
    if outline == nil then
        outline = false
        local position = font.offsets[index + 1]
        if position then
            outline = SwfShape.glyph(Reader(font.bytes, position), font.tolerance)
        end
        font.glyphs[index] = outline
    end
    return outline or nil
end

-- DefineFont does not tell how many glyphs it has. Its table of offsets does: the first glyph comes
-- right after it, so the first offset is the size of the table, at 2 bytes each.
function readOldOffsets(reader)
    local start = reader.pos
    local tableSize = reader:u16()
    local offsets = { start + tableSize }
    for i = 2, tableSize / 2 do
        offsets[i] = start + reader:u16()
    end
    return offsets
end

-- Where each glyph is, where the table of codes is (nil without layout), and whether the codes have
-- 16 bits. Nothing when there are no glyphs.
function readOffsets(reader)
    -- step over the head, up to the count of glyphs
    local flags = reader:u8()
    reader:u8() -- language
    local nameLength = reader:u8()
    reader:skip(nameLength)

    local count = reader:u16()
    if count == 0 then
        return nil
    end

    -- each offset counts from the start of this table
    local isWide = bit.band(flags, HAS_WIDE_OFFSETS) ~= 0
    local start = reader.pos
    local offsets = {}
    for i = 1, count do
        offsets[i] = start + readOffset(reader, isWide)
    end

    -- the codes come after the outlines, where the offset after the last one says
    local codesAt = nil
    if bit.band(flags, HAS_LAYOUT) ~= 0 then
        codesAt = start + readOffset(reader, isWide)
    end
    return offsets, codesAt, bit.band(flags, HAS_WIDE_CODES) ~= 0
end

-- An offset has 32 bits in a big font, and 16 in the others.
function readOffset(reader, isWide)
    if isWide then
        return reader:u32()
    end
    return reader:u16()
end

-- glyph index (1-based) -> character code, from a reader at the table of codes.
function readCodes(font, reader)
    local codes = {}
    for i = 1, #font.offsets do
        if font.isWideCodes then
            codes[i] = reader:u16()
        else
            codes[i] = reader:u8()
        end
    end
    return codes
end

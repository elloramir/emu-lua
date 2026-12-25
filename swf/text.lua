-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- DefineText and DefineText2 -> a shape like the ones of swf/shape.lua: the glyphs of the embedded
-- fonts, placed and sized as the text says, in one solid fill for each color. A static text then
-- goes through the tessellation workers like any shape. Nothing here touches love.graphics.
-- Reference: SWF File Format Specification 19, chapter 10, "Static text tags"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
SwfText = {}

local DEFINE_TEXT2 = 33 -- its colors have alpha

-- What a record changes for the glyphs that follow it. No flags at all is the end of the text.
local HAS_X     = 0x01
local HAS_Y     = 0x02
local HAS_COLOR = 0x04
local HAS_FONT  = 0x08

local band = bit.band

local open, readStyle, fontOf, drawGlyphs, readLetters, readGlyph, fillOf, addGlyph

-- The shape of the text tag `bytes`. `fonts` are those of its file:
-- font id -> { bytes, type }.
function SwfText.parse(bytes, tagType, fonts)
    local text = open(bytes, tagType, fonts)
    local reader = text.reader

    local flags = reader:u8()
    while flags ~= 0 do
        readStyle(text, flags)
        drawGlyphs(text)
        flags = reader:u8()
    end

    -- a color that only wrote spaces has nothing to draw
    local shape = { fills = {}, lines = {} }
    for _, fill in ipairs(text.fills) do
        if #fill.edges > 0 then
            shape.fills[#shape.fills + 1] = fill
        end
    end
    return shape
end

-- What the text says, in the order it was written: "" when its fonts do not have the characters.
function SwfText.read(bytes, tagType, fonts)
    local text = open(bytes, tagType, fonts)
    local letters = {}
    local flags = text.reader:u8()
    while flags ~= 0 do
        readStyle(text, flags)
        readLetters(text, letters)
        flags = text.reader:u8()
    end
    return table.concat(letters)
end

-- The head of the tag: the state the records are read with.
function open(bytes, tagType, fonts)
    local reader = Reader(bytes)
    reader:u16() -- id
    reader:rect() -- bounds, which File:shapeBounds reads
    return {
        reader = reader,
        matrix = reader:matrix(),
        glyphBits = reader:u8(),
        advanceBits = reader:u8(),
        hasAlpha = tagType == DEFINE_TEXT2,
        fontTags = fonts,
        fonts = {},       -- font id -> font already read, or false
        fills = {},       -- in the order their colors appear
        fillByColor = {},

        -- the pen: what the next glyph is drawn with
        font = nil,
        color = { 0, 0, 0, 1 },
        height = 0,
        x = 0,
        y = 0,
    }
end

-- The height comes with the font, but after the position.
function readStyle(text, flags)
    local reader = text.reader

    -- the pen keeps what the record does not say
    if band(flags, HAS_FONT) ~= 0 then
        text.font = fontOf(text, reader:u16())
    end
    if band(flags, HAS_COLOR) ~= 0 then
        text.color = reader:color(text.hasAlpha)
    end
    if band(flags, HAS_X) ~= 0 then
        text.x = reader:s16() / Reader.TWIPS
    end
    if band(flags, HAS_Y) ~= 0 then
        text.y = reader:s16() / Reader.TWIPS
    end

    -- the height has no flag of its own
    if band(flags, HAS_FONT) ~= 0 then
        text.height = reader:u16()
    end
end

function fontOf(text, id)
    local font = text.fonts[id]
    if font == nil then
        font = false
        local tag = text.fontTags[id]
        if tag then
            font = SwfFont.read(tag.bytes, tag.type)
        end
        text.fonts[id] = font
    end
    return font
end

-- Adds the glyphs of a record to the fill of its color, moving the pen over them.
function drawGlyphs(text)
    local edges = fillOf(text).edges
    for _ = 1, text.reader:u8() do
        local index, advance = readGlyph(text)
        local outline = text.font and SwfFont.glyph(text.font, index)
        if outline then
            addGlyph(text, outline, edges)
        end
        text.x = text.x + advance
    end
end

-- Adds the characters of a record to `letters`.
function readLetters(text, letters)
    local characters = text.font and SwfFont.characters(text.font) or {}
    for _ = 1, text.reader:u8() do
        local code = characters[readGlyph(text) + 1]
        if code then
            letters[#letters + 1] = utf8.char(code)
        end
    end
end

-- The index of the next glyph in its font (from 0), and how far the pen goes after it, in pixels.
function readGlyph(text)
    local index = text.reader:bits(text.glyphBits)
    return index, text.reader:distance(text.advanceBits)
end

-- The fill of the current color, the same one every time the color comes back.
function fillOf(text)
    local key = table.concat(text.color, ",")
    local fill = text.fillByColor[key]
    if not fill then
        fill = { kind = "solid", color = text.color, edges = {} }
        text.fillByColor[key] = fill
        text.fills[#text.fills + 1] = fill
    end
    return fill
end

-- The glyph at the pen, scaled to the height of the text, through the matrix of the text. The
-- height is in twips and the outline in units / 20, so the scale leaves pixels.
function addGlyph(text, outline, edges)
    local m = text.matrix
    local penX, penY = text.x, text.y
    local scale = text.height / text.font.em
    for i = 1, #outline, 2 do
        local x, y = penX + outline[i] * scale, penY + outline[i + 1] * scale
        edges[#edges + 1] = m.a * x + m.c * y + m.tx
        edges[#edges + 1] = m.b * x + m.d * y + m.ty
    end
end

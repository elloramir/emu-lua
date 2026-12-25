-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- One font, in one style: its measures as parts of an em, and the triangles of its glyphs, made
-- when a text first has them. FontBook gives them by name.
--
-- A glyph is { advance, vertices = { x, y, ... }, indices = { ... } }: how far the next one goes,
-- and its triangles from the origin on the baseline, all in ems, y down.
-- Reference: chapter 10, "Fonts and Text", of https://open-flash.github.io/mirrors/swf-spec-19.pdf
FontFace = Object:extend()

local TOLERANCE = 0.0025 -- of an em, for the curves of a glyph
local WHITE = { 1, 1, 1, 1 }
local OUTLINE_UNIT = 20 -- outlines come in units of the font / 20
local TAB, NO_BREAK_SPACE, SPACE = 9, 160, 32
local TAB_SPACES = 4 -- a tab is as wide as this many spaces

-- How far the letters go from the baseline in a face that has none.
local ASCENT, DESCENT = 0.9, 0.21

local readGlyph, trianglesOf

-- `entry` is { bytes, kind }: a font tag, which FontBook only takes with a layout; nil for a face
-- without letters. `isBold` and `isItalic` are the style it was found by.
function FontFace:new(entry, isBold, isItalic)
    self.isBold, self.isItalic = isBold, isItalic
    self.glyphs = {} -- character -> glyph, false for none
    self.ascent, self.descent = ASCENT, DESCENT
    self.font = nil -- as SwfFont.read gives it
    self.layout = nil -- { codes, advances }: character -> place of its glyph, and their widths
    if not entry then
        return
    end

    self.font = SwfFont.read(entry.bytes, entry.kind)
    self.font.tolerance = self.font.em / OUTLINE_UNIT * TOLERANCE
    self.layout = SwfFont.layout(self.font)
    self.ascent = self.layout.ascent / self.font.em
    self.descent = self.layout.descent / self.font.em
end

-- The glyph of a character, from the fallback font when this one lacks it; false when no font has
-- it.
function FontFace:glyph(code)
    local glyph = self.glyphs[code]
    if glyph ~= nil then
        return glyph
    end
    glyph = readGlyph(self, code)
    if not glyph then
        local fallback = FontBook.fallback(self.isBold, self.isItalic)
        glyph = fallback ~= self and fallback:glyph(code)
    end
    self.glyphs[code] = glyph or false
    return self.glyphs[code]
end

function readGlyph(face, code)
    local font, layout = face.font, face.layout
    if not font then
        return false
    end
    local index = layout.codes[code]
    if not index and (code == TAB or code == NO_BREAK_SPACE) then
        index = layout.codes[SPACE]
    end
    if not index then
        return false
    end

    local glyph = trianglesOf(SwfFont.glyph(font, index), OUTLINE_UNIT / font.em)
    glyph.advance = (layout.advances[index + 1] or 0) / font.em
    if code == TAB then
        glyph.advance = glyph.advance * TAB_SPACES
    end
    return glyph
end

-- `outline` is a list of edges, x0, y0, x1, y1 each.
function trianglesOf(outline, scale)
    local glyph = { vertices = {}, indices = {} }
    if not outline or #outline == 0 then
        return glyph
    end
    local shape = { fills = { { kind = "solid", color = WHITE, edges = outline } }, lines = {} }
    local triangles = Tessellator.shape(shape)
    local from, to = triangles.vertices, glyph.vertices
    for i = 0, triangles.count - 1 do
        to[#to + 1] = from[i * Tessellator.STRIDE + 1] * scale
        to[#to + 1] = from[i * Tessellator.STRIDE + 2] * scale
    end
    glyph.indices = triangles.indices
    return glyph
end

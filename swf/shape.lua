-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- DefineShape, DefineShape2, 3 and 4 -> the shape that math/tessellator.lua makes
-- triangles of (its fields are in ShapeBuilder:finish). The morph shapes are
-- in swf/morph.lua.
-- Nothing here touches love.graphics: it runs on the worker threads.
-- Reference: SWF File Format Specification 19, chapter 6, "Shape tags"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
SwfShape = {}

local DEFINE_SHAPE  = 2
local DEFINE_SHAPE4 = 83

local readOutline, readNewStyles, styleIndex

-- `bytes` are those of the tag, from the id on, and `tagType` is its number.
function SwfShape.parse(bytes, tagType)
    local reader = Reader(bytes)
    reader:u16() -- id
    reader:rect() -- bounds, which File:shapeBounds reads
    if tagType == DEFINE_SHAPE4 then
        reader:rect() -- the same without the lines
        reader:u8()   -- scaling flags
    end

    local fills, lines = {}, {}
    ShapeStyles.readFills(reader, tagType, fills)
    ShapeStyles.readLines(reader, tagType, lines)
    return readOutline(reader, tagType, fills, lines):finish(fills, lines)
end

-- The outline of a glyph of a font, as the edges of its fill: { x0, y0, x1, y1, ... } in the units
-- of the font divided by 20, as the reader takes them for twips. A glyph has no styles of its own:
-- it is drawn with the first fill. `tolerance` is how far from its curves the edges can be, in the
-- same units: by default it is 0.2, which is 4 units of the font.
function SwfShape.glyph(reader, tolerance)
    local builder = readOutline(reader, DEFINE_SHAPE, {}, {}, tolerance)
    return builder.fillEdges[1] or {}
end

-- Reads the records into a ShapeBuilder. Styles found on the way go to `fills` and `lines`.
function readOutline(reader, tagType, fills, lines, tolerance)
    local builder = ShapeBuilder(tolerance)
    local records = ShapeRecords(reader)
    local fillBase, lineBase = 0, 0 -- how many styles come before those the indices refer to
    local x, y = 0, 0 -- where the pen is

    local kind = records:next()
    while kind do
        if kind == "style" then
            -- the indices of a record that also brings new styles refer to those new styles
            if records.hasNewStyles then
                fillBase, lineBase = #fills, #lines
                builder:newLayer(fillBase, lineBase)
                readNewStyles(records, tagType, fills, lines)
            end
            builder:setStyles(
                styleIndex(records.fill0, fillBase),
                styleIndex(records.fill1, fillBase),
                styleIndex(records.line, lineBase)
            )
        elseif kind == "curve" then
            builder:curve(x, y, records.cx, records.cy, records.x, records.y)
        else
            builder:edge(x, y, records.x, records.y)
        end

        x, y = records.x, records.y
        kind = records:next()
    end
    return builder
end

-- The styles in the middle of an outline. The records go on after them, with indices of another
-- size.
function readNewStyles(records, tagType, fills, lines)
    local reader = records.reader
    ShapeStyles.readFills(reader, tagType, fills)
    ShapeStyles.readLines(reader, tagType, lines)
    records:readIndexSizes()
end

-- The index of a record in the whole list of styles. 0 (no style) and nil (no change) stay.
function styleIndex(index, base)
    if index and index > 0 then
        return base + index
    end
    return index
end

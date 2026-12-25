-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- DefineMorphShape and DefineMorphShape2: a shape that goes from one outline to another as the
-- `ratio` of its placement goes from 0 to 1. Both outlines are read once, and the shape is made of
-- them at any ratio. It runs on the worker threads too.
-- Reference: SWF File Format Specification 19, chapter 9, "Shape Morphing"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
SwfMorph = {}

local DEFINE_MORPH_SHAPE2 = 84

local readFills, readFill, readStops, readLines, readLineColors
local readRecords, copyRecord
local pairRecords, nextOfKind, pairEdge, pairStyle
local fillAt, stopsAt, outlineAt, lerp, lerpColor, lerpMatrix

-- Both ends of a morph, as SwfMorph.at takes them, from the bytes of its tag, from the id on, and
-- the number of the tag: { fills, lines, records }. What ends in 0 is of the start outline, and in
-- 1 of the end one:
--   fills    { kind, color0, color1 | id, repeating | stops, matrix0, matrix1 }
--   lines    { width0, width1, color0, color1 }
--   records  { kind = "style", fill0, fill1, line, x0, y0, x1, y1 }  here fill0 and fill1 are the
--            two sides of the edges; nil for what does not change, and no point without a move
--            { kind = "edge", curved, cx0, cy0, x0, y0, cx1, cy1, x1, y1 }  the control point and
--            the end of the edge
function SwfMorph.parse(bytes, tagType)
    local reader = Reader(bytes)
    reader:u16() -- id
    reader:rect() -- bounds of the start and of the end, which File:shapeBounds reads
    reader:rect()
    if tagType == DEFINE_MORPH_SHAPE2 then
        reader:rect() -- the same without the lines
        reader:rect()
        reader:u8() -- scaling flags
    end

    -- the offset of the end outline counts from after itself
    local offset = reader:u32()
    local endReader = Reader(bytes, reader.pos + offset)

    -- the fields are read in the order of the file
    local fills = readFills(reader)
    local lines = readLines(reader, tagType)
    local records = pairRecords(readRecords(reader), readRecords(endReader))
    return { fills = fills, lines = lines, records = records }
end

-- The shape of a morph at `ratio`, like the ones of SwfShape.parse.
function SwfMorph.at(morph, ratio)
    local fills, lines = {}, {}
    for i, fill in ipairs(morph.fills) do
        fills[i] = fillAt(fill, ratio)
    end
    for i, line in ipairs(morph.lines) do
        lines[i] = {
            width = lerp(line.width0, line.width1, ratio),
            color = lerpColor(line.color0, line.color1, ratio),
        }
    end

    return outlineAt(morph.records, ratio):finish(fills, lines)
end

-- The box of a morph at `ratio`, from those of its start and of its end.
function SwfMorph.bounds(startBounds, endBounds, ratio)
    local bounds = {}
    for i = 1, 4 do
        bounds[i] = lerp(startBounds[i], endBounds[i], ratio)
    end
    return bounds
end

function readFills(reader)
    local fills = {}
    for i = 1, ShapeStyles.readCount(reader, true) do
        fills[i] = readFill(reader)
    end
    return fills
end

function readFill(reader)
    local kind, isFocal, isRepeating = ShapeStyles.readFillKind(reader)
    local fill = { kind = kind }
    if kind == "solid" then
        fill.color0, fill.color1 = reader:color(true), reader:color(true)
        return fill
    end
    if kind == "bitmap" then
        fill.id = reader:u16()
        fill.repeating = isRepeating
        fill.matrix0, fill.matrix1 = reader:matrix(), reader:matrix()
        return fill
    end

    -- what is left are the gradients
    fill.matrix0, fill.matrix1 = reader:matrix(), reader:matrix()
    fill.stops = readStops(reader)
    if isFocal then
        reader:fixed8() -- focal point, of the start and of the end
        reader:fixed8()
    end
    return fill
end

function readStops(reader)
    local stops = {}
    for i = 1, reader:u8() do
        local ratio0, color0 = reader:u8() / 255, reader:color(true)
        local ratio1, color1 = reader:u8() / 255, reader:color(true)
        stops[i] = { ratio0 = ratio0, color0 = color0, ratio1 = ratio1, color1 = color1 }
    end
    return stops
end

function readLines(reader, tagType)
    local lines = {}
    for i = 1, ShapeStyles.readCount(reader, true) do
        local line = {}
        line.width0, line.width1 = reader:u16() / Reader.TWIPS, reader:u16() / Reader.TWIPS
        line.color0, line.color1 = readLineColors(reader, tagType)
        lines[i] = line
    end
    return lines
end

function readLineColors(reader, tagType)
    local hasFill = tagType == DEFINE_MORPH_SHAPE2 and ShapeStyles.skipLineSettings(reader)
    if not hasFill then
        return reader:color(true), reader:color(true)
    end

    local fill = readFill(reader)
    return ShapeStyles.lineColor(fill, "color0"), ShapeStyles.lineColor(fill, "color1")
end

-- The records of one outline, all at once, as they are paired with those of the other:
--   { kind = "style", fill0, fill1, line, x, y }  x and y only for a move
--   { kind = "edge", curved, cx, cy, x, y }
function readRecords(reader)
    local records = ShapeRecords(reader)
    local list = {}
    local kind = records:next()
    while kind do
        list[#list + 1] = copyRecord(records, kind)
        kind = records:next()
    end
    return list
end

-- What `records` has just read. It has to be copied: the next step writes over it.
function copyRecord(records, kind)
    if kind ~= "style" then
        return {
            kind = "edge",
            curved = kind == "curve",
            cx = records.cx,
            cy = records.cy,
            x = records.x,
            y = records.y,
        }
    end

    local record = {
        kind = "style",
        fill0 = records.fill0,
        fill1 = records.fill1,
        line = records.line,
    }
    if records.hasMoved then
        record.x, record.y = records.x, records.y
    end
    return record
end

-- The records of both outlines go in pairs: every edge with an edge and every move with a move.
-- The end outline has no style changes other than its moves.
function pairRecords(starts, ends)
    local records = {}
    local index = 1
    for _, first in ipairs(starts) do
        local second
        if first.kind == "edge" then
            -- an end outline with fewer edges cuts the shape there
            second, index = nextOfKind(ends, index, "edge")
            if not second then
                break
            end
            records[#records + 1] = pairEdge(first, second)
        else
            -- a style change without a move has no partner in the end outline
            if first.x then
                second, index = nextOfKind(ends, index, "style")
            end
            records[#records + 1] = pairStyle(first, second)
        end
    end
    return records
end

-- The first record of `kind` from `index` on (nil when there is none), and the index after it.
function nextOfKind(records, index, kind)
    while records[index] and records[index].kind ~= kind do
        index = index + 1
    end
    return records[index], index + 1
end

function pairEdge(first, second)
    return {
        kind = "edge",
        curved = first.curved or second.curved,
        cx0 = first.cx, cy0 = first.cy, x0 = first.x, y0 = first.y,
        cx1 = second.cx, cy1 = second.cy, x1 = second.x, y1 = second.y,
    }
end

-- Without a move to pair with (`second` is nil, or has no point), the point does not change.
function pairStyle(first, second)
    local record = { kind = "style", fill0 = first.fill0, fill1 = first.fill1, line = first.line }
    if first.x then
        local target = first
        if second and second.x then
            target = second
        end
        record.x0, record.y0 = first.x, first.y
        record.x1, record.y1 = target.x, target.y
    end
    return record
end

function fillAt(fill, ratio)
    local style = { kind = fill.kind, id = fill.id, repeating = fill.repeating }
    if fill.color0 then
        style.color = lerpColor(fill.color0, fill.color1, ratio)
    end
    if fill.matrix0 then
        style.matrix = lerpMatrix(fill.matrix0, fill.matrix1, ratio)
    end
    if fill.stops then
        style.stops = stopsAt(fill.stops, ratio)
    end
    return style
end

function stopsAt(stops, ratio)
    local out = {}
    for i, stop in ipairs(stops) do
        out[i] = {
            ratio = lerp(stop.ratio0, stop.ratio1, ratio),
            color = lerpColor(stop.color0, stop.color1, ratio),
        }
    end
    return out
end

-- The outline at `ratio`, in a ShapeBuilder.
function outlineAt(records, ratio)
    local builder = ShapeBuilder()
    local x, y = 0, 0 -- where the pen is
    for _, record in ipairs(records) do
        -- the point the record leaves the pen at; only a style change can have none
        local endX, endY = x, y
        if record.x0 then
            endX = lerp(record.x0, record.x1, ratio)
            endY = lerp(record.y0, record.y1, ratio)
        end

        if record.kind == "style" then
            builder:setStyles(record.fill0, record.fill1, record.line)
        elseif record.curved then
            local cx = lerp(record.cx0, record.cx1, ratio)
            local cy = lerp(record.cy0, record.cy1, ratio)
            builder:curve(x, y, cx, cy, endX, endY)
        else
            builder:edge(x, y, endX, endY)
        end
        x, y = endX, endY
    end
    return builder
end

function lerp(from, to, t)
    return from + (to - from) * t
end

function lerpColor(from, to, t)
    return {
        lerp(from[1], to[1], t),
        lerp(from[2], to[2], t),
        lerp(from[3], to[3], t),
        lerp(from[4], to[4], t),
    }
end

function lerpMatrix(from, to, t)
    return {
        a  = lerp(from.a, to.a, t),
        b  = lerp(from.b, to.b, t),
        c  = lerp(from.c, to.c, t),
        d  = lerp(from.d, to.d, t),
        tx = lerp(from.tx, to.tx, t),
        ty = lerp(from.ty, to.ty, t),
    }
end

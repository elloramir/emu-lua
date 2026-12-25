-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The fill and line styles of a shape, and the parts of them that a morph shape has as well
-- (swf/morph.lua). What each tag has depends on its type.
-- Reference: SWF File Format Specification 19, chapter 6, "Fill styles" and "Line styles", and
-- chapter 7, "Gradients" (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
ShapeStyles = {}

local DEFINE_SHAPE2 = 22 -- from here on, lists can have more than 254 styles
local DEFINE_SHAPE3 = 32 -- from here on, colors have alpha
local DEFINE_SHAPE4 = 83 -- its line styles have caps, joins and fills

local LONG_LIST = 255 -- the count that says the real one follows in 16 bits
local MITER_JOIN = 2

-- Codes of the fills that are not only what their kind says.
local FOCAL_GRADIENT        = 0x13
local REPEATING_BITMAP      = 0x40
local HARD_REPEATING_BITMAP = 0x42 -- without smoothing

local FILL_KINDS = {
    [0x00] = "solid",
    [0x10] = "linear",
    [0x12] = "radial",
    [FOCAL_GRADIENT] = "radial",
    [REPEATING_BITMAP] = "bitmap",
    [0x41] = "bitmap", -- clipped
    [HARD_REPEATING_BITMAP] = "bitmap",
    [0x43] = "bitmap", -- clipped, without smoothing
}

local WHITE = { 1, 1, 1, 1 }

local readFill, readGradient, readLine

-- Appends to `out` a list of fills:
--   { kind = "solid", color }
--   { kind = "linear" or "radial", matrix, stops = { { ratio, color } } }, ratio from 0 to 1
--   { kind = "bitmap", id, matrix, repeating }
function ShapeStyles.readFills(reader, tagType, out)
    for _ = 1, ShapeStyles.readCount(reader, tagType >= DEFINE_SHAPE2) do
        out[#out + 1] = readFill(reader, tagType >= DEFINE_SHAPE3)
    end
end

-- Appends to `out` a list of lines: { width, color, fill }. A line that has a `fill` is painted
-- with it (see ShapeStyles.lineColor for when it is not).
function ShapeStyles.readLines(reader, tagType, out)
    for _ = 1, ShapeStyles.readCount(reader, tagType >= DEFINE_SHAPE2) do
        out[#out + 1] = readLine(reader, tagType)
    end
end

function ShapeStyles.readCount(reader, canBeLong)
    local count = reader:u8()
    if canBeLong and count == LONG_LIST then
        count = reader:u16()
    end
    return count
end

-- Three answers: the kind of a fill, whether it is a gradient with a focal point, and whether it
-- is a bitmap that repeats (the others stretch the pixels of the edge). An unknown fill is an
-- error: its size is not known, so nothing after it could be read.
function ShapeStyles.readFillKind(reader)
    local code = reader:u8()
    local kind = FILL_KINDS[code]
    if not kind then
        error("unknown fill style " .. code)
    end
    local isFocal = code == FOCAL_GRADIENT
    local isRepeating = code == REPEATING_BITMAP or code == HARD_REPEATING_BITMAP
    return kind, isFocal, isRepeating
end

-- Steps over the caps and joins of a line style of DefineShape4 or DefineMorphShape2, which are not
-- drawn. Answers whether a fill comes next, instead of a color.
function ShapeStyles.skipLineSettings(reader)
    reader:bits(2) -- start cap
    local join = reader:bits(2)
    local hasFill = reader:flag()
    reader:bits(8) -- no horizontal or vertical scale, pixel hinting, reserved
    reader:bits(1) -- no close
    reader:bits(2) -- end cap
    if join == MITER_JOIN then
        reader:u16() -- miter limit
    end
    return hasFill
end

-- The color of a line that has a fill, for when the line is not painted with it: in a morph shape,
-- and when the matrix of the fill flattens it. That of a solid fill, the first of a gradient, white
-- for a bitmap. `key` is the field the color is in: "color", or "color0" and "color1" in a morph.
function ShapeStyles.lineColor(fill, key)
    local source = fill
    if fill.stops then
        source = fill.stops[1]
    end
    return source[key] or WHITE
end

function readFill(reader, hasAlpha)
    local kind, isFocal, isRepeating = ShapeStyles.readFillKind(reader)
    if kind == "solid" then
        return { kind = kind, color = reader:color(hasAlpha) }
    end
    if kind == "bitmap" then
        local id = reader:u16()
        return { kind = kind, id = id, matrix = reader:matrix(), repeating = isRepeating }
    end

    -- what is left are the gradients
    local matrix = reader:matrix()
    return { kind = kind, matrix = matrix, stops = readGradient(reader, hasAlpha, isFocal) }
end

function readGradient(reader, hasAlpha, isFocal)
    reader:bits(4) -- spread and interpolation
    local stops = {}
    for i = 1, reader:bits(4) do
        local ratio = reader:u8() / 255
        stops[i] = { ratio = ratio, color = reader:color(hasAlpha) }
    end
    if isFocal then
        reader:fixed8() -- the focal point: drawn as if it were in the center
    end
    return stops
end

function readLine(reader, tagType)
    local width = reader:u16() / Reader.TWIPS
    local hasFill = tagType == DEFINE_SHAPE4 and ShapeStyles.skipLineSettings(reader)
    if not hasFill then
        return { width = width, color = reader:color(tagType >= DEFINE_SHAPE3) }
    end

    local fill = readFill(reader, true)
    return { width = width, color = ShapeStyles.lineColor(fill, "color"), fill = fill }
end

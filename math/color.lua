-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The color changes of an object (its color transform and its ColorMatrix filters) as one matrix,
-- and the colors that code gives as 0xRRGGBB.
--
-- A color matrix is a flat list, row by row: 4 rows (what red, green, blue and alpha become) of 5
-- numbers (how much of each of the four they take, and an offset from 0 to 1). A 21st number is
-- always 1: an instance has it as the flag "has a color matrix" (see
-- render/instancebuffer.lua). No matrix (nil) means no change.
--
-- Each shape gets the matrix of everything above it in the tree. Flash filters the picture of the
-- whole object instead, so this is exact for opaque shapes and close where translucent ones
-- overlap.
--
-- References:
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/geom/ColorTransform.html
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/filters/ColorMatrixFilter.html
Color = {}

local COLUMNS = 5 -- the last one has the offsets
local FLAG = 21 -- place of the number that is always 1

-- The color matrix of a ColorMatrix filter, `numbers`: 20 of them, with offsets from 0 to 255.
function Color.ofFilter(numbers)
    local matrix = {}
    for i = 1, 4 * COLUMNS do
        matrix[i] = numbers[i]
    end
    for offset = COLUMNS, 4 * COLUMNS, COLUMNS do
        matrix[offset] = matrix[offset] / 255
    end
    matrix[FLAG] = 1
    return matrix
end

-- The one of a color transform: `m` has the four multipliers and then the four offsets.
function Color.ofTransform(m)
    return {
        m[1], 0,    0,    0,    m[5],
        0,    m[2], 0,    0,    m[6],
        0,    0,    m[3], 0,    m[7],
        0,    0,    0,    m[4], m[8],
        1,
    }
end

-- The matrix that paints all in one color, keeping its shape: `a` is how opaque it is.
function Color.flat(r, g, b, a)
    return {
        0, 0, 0, 0, r,
        0, 0, 0, 0, g,
        0, 0, 0, 0, b,
        0, 0, 0, a, 0,
        1,
    }
end

-- The matrix that applies `inner` and then `outer`. Either can be nil.
function Color.compose(inner, outer)
    if not inner then
        return outer
    end
    if not outer then
        return inner
    end

    -- the product of the two, as if both had a fifth row 0, 0, 0, 0, 1: that is why the last column
    -- also takes the offset of `outer`
    local out = {}
    for row = 0, 3 do
        local base = row * COLUMNS
        for column = 1, COLUMNS do
            local sum = 0
            if column == COLUMNS then
                sum = outer[base + COLUMNS]
            end
            for k = 0, 3 do
                sum = sum + outer[base + k + 1] * inner[k * COLUMNS + column]
            end
            out[base + column] = sum
        end
    end
    out[FLAG] = 1
    return out
end

-- 0xRRGGBB (nil is black) -> red, green and blue from 0 to 1.
function Color.fromHex(color)
    color = math.floor(color or 0)
    local r = math.floor(color / 65536) % 256
    local g = math.floor(color / 256) % 256
    local b = color % 256
    return r / 255, g / 255, b / 255
end

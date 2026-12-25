-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The filter list of a PlaceObject3, as it is in the file: how each one is drawn is decided in
-- render/filterpass.lua. Bevels, gradient filters and convolutions are stepped over.
-- Reference: SWF File Format Specification 19, chapter 3, from "Color Matrix filter" to "Gradient
-- Glow and Gradient Bevel filters" (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
SwfFilters = {}

-- The number of each filter in the file.
local DROP_SHADOW    = 0
local BLUR           = 1
local GLOW           = 2
local BEVEL          = 3
local GRADIENT_GLOW  = 4
local CONVOLUTION    = 5
local COLOR_MATRIX   = 6
local GRADIENT_BEVEL = 7

-- Sizes in bytes of what is stepped over.
local BEVEL_SIZE         = 27
local GRADIENT_STOP_SIZE = 5  -- rgba and ratio
local GRADIENT_SETTINGS  = 19 -- blur, angle, distance, strength and flags
local CONVOLUTION_HEAD   = 8  -- divisor and bias
local CONVOLUTION_TAIL   = 5  -- a color and a byte of flags
local FLOAT_SIZE         = 4

-- Flags of a glow or a shadow. The 5 low bits are the quality.
local INNER      = 0x80
local KNOCKOUT   = 0x40
local HAS_SOURCE = 0x20 -- of a shadow: clear when only the shadow is drawn
local QUALITY    = 0x1f

local readBlur, readGlow, readColorMatrix, skipFilter, skipGradient, skipConvolution

-- The filters that are not stepped over, in order. Each is one of
--   { matrix }         a color matrix: 4 rows (red, green, blue, alpha) of 5 numbers, the last one
--                      of each an offset on a 0-255 scale
--   { blur = values }  blurX, blurY, quality
--   { glow = values }  a glow or a shadow: color, blurX, blurY, strength, quality, inner, knockout,
--                      hideObject, and of a shadow also angle (radians) and distance
-- The sizes are in pixels, the colors { r, g, b, a } from 0 to 1, and `quality` is how many times
-- the blur is done.
function SwfFilters.read(reader)
    local filters = {}
    for _ = 1, reader:u8() do
        local id = reader:u8()
        if id == COLOR_MATRIX then
            filters[#filters + 1] = { matrix = readColorMatrix(reader) }
        elseif id == GLOW or id == DROP_SHADOW then
            filters[#filters + 1] = { glow = readGlow(reader, id == DROP_SHADOW) }
        elseif id == BLUR then
            filters[#filters + 1] = { blur = readBlur(reader) }
        else
            skipFilter(reader, id)
        end
    end
    return filters
end

function readBlur(reader)
    local blurX, blurY = reader:ufixed16(), reader:ufixed16()
    local quality = math.floor(reader:u8() / 8) -- the 5 high bits
    return { blurX = blurX, blurY = blurY, quality = quality }
end

-- A glow, or a drop shadow, which also says where it falls.
function readGlow(reader, isShadow)
    local values = { color = reader:color(true) }
    values.blurX, values.blurY = reader:ufixed16(), reader:ufixed16()
    if isShadow then
        values.angle = reader:fixed16() -- radians
        values.distance = reader:fixed16() -- pixels
    end
    values.strength = reader:ufixed8()

    local flags = reader:u8()
    values.inner = bit.band(flags, INNER) ~= 0
    values.knockout = bit.band(flags, KNOCKOUT) ~= 0
    values.hideObject = isShadow and bit.band(flags, HAS_SOURCE) == 0
    values.quality = bit.band(flags, QUALITY)
    return values
end

function readColorMatrix(reader)
    local matrix = {}
    for i = 1, 20 do
        matrix[i] = reader:float()
    end
    return matrix
end

function skipFilter(reader, id)
    if id == BEVEL then
        reader:skip(BEVEL_SIZE)
    elseif id == GRADIENT_GLOW or id == GRADIENT_BEVEL then
        skipGradient(reader)
    elseif id == CONVOLUTION then
        skipConvolution(reader)
    end
end

function skipGradient(reader)
    local colors = reader:u8()
    reader:skip(colors * GRADIENT_STOP_SIZE + GRADIENT_SETTINGS)
end

function skipConvolution(reader)
    local columns, rows = reader:u8(), reader:u8()
    reader:skip(CONVOLUTION_HEAD + columns * rows * FLOAT_SIZE + CONVOLUTION_TAIL)
end

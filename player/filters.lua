-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- From the filters of a script (flash/filters/types.lua) to what the renderer draws, the list in
-- render/filterpass.lua: color matrices, blurs, glows and shadows. Bevels are not drawn.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/filters/package-detail.html
Filters = {}

local NULL = AVMValues.NULL

local plainOf = {} -- name of a class -> function(filter): what is drawn of it, nil for nothing

local glowValues

-- `list` is an array of a script, or null. Nil when nothing of it is drawn.
function Filters.plain(list)
    if list == nil or list == NULL then
        return nil
    end
    local plain = {}
    for i = 0, list.length - 1 do
        plain[#plain + 1] = Filters.plainOne(list[i]) -- nil adds nothing
    end
    return #plain > 0 and plain or nil
end

-- The same of one filter, or nil.
function Filters.plainOne(filter)
    if not filter or filter == NULL then
        return nil
    end
    local read = plainOf[getmetatable(filter).name]
    return read and read(filter)
end

-- 4 rows of 5 numbers: see SwfFilters.read.
function plainOf.ColorMatrixFilter(filter)
    if filter.matrix == NULL then
        return nil
    end
    local matrix = {}
    for i = 1, 20 do
        matrix[i] = AVMValues.number(filter.matrix[i - 1] or 0)
    end
    return { matrix = matrix }
end

function plainOf.BlurFilter(filter)
    return FilterPass.blur(filter.blurX, filter.blurY, filter.quality)
end

function plainOf.GlowFilter(filter)
    return FilterPass.glow(glowValues(filter))
end

-- A glow that falls to a side. A script gives the angle in degrees, and a file in radians.
function plainOf.DropShadowFilter(filter)
    local values = glowValues(filter)
    values.distance = filter.distance
    values.angle = math.rad(filter.angle)
    values.hideObject = filter.hideObject
    return FilterPass.glow(values)
end

-- What FilterPass.glow takes: these are common to glows and shadows.
function glowValues(filter)
    local r, g, b = Color.fromHex(filter.color)
    return {
        color = { r, g, b, math.min(1, math.max(0, filter.alpha)) },
        blurX = filter.blurX, blurY = filter.blurY, strength = filter.strength,
        quality = filter.quality, inner = filter.inner, knockout = filter.knockout,
    }
end

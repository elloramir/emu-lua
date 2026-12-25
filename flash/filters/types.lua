-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The classes that extend BitmapFilter. They only hold what a script writes: nothing changes on the
-- screen until it gives a list of them to an object, see player/filters.lua.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/filters/package-detail.html
local NULL = AVMValues.NULL

-- Name of a class -> its fields, which are the arguments of its constructor too, in this order:
-- { name, type, what it starts as }.
local FILTERS = {
    GlowFilter = {
        { "color", "uint", 0xFF0000 }, { "alpha", "Number", 1 }, { "blurX", "Number", 6 },
        { "blurY", "Number", 6 }, { "strength", "Number", 2 }, { "quality", "int", 1 },
        { "inner", "Boolean", false }, { "knockout", "Boolean", false },
    },
    DropShadowFilter = {
        { "distance", "Number", 4 }, { "angle", "Number", 45 }, { "color", "uint", 0 },
        { "alpha", "Number", 1 }, { "blurX", "Number", 4 }, { "blurY", "Number", 4 },
        { "strength", "Number", 1 }, { "quality", "int", 1 }, { "inner", "Boolean", false },
        { "knockout", "Boolean", false }, { "hideObject", "Boolean", false },
    },
    BlurFilter = {
        { "blurX", "Number", 4 }, { "blurY", "Number", 4 }, { "quality", "int", 1 },
    },
    BevelFilter = {
        { "distance", "Number", 4 }, { "angle", "Number", 45 },
        { "highlightColor", "uint", 0xFFFFFF }, { "highlightAlpha", "Number", 1 },
        { "shadowColor", "uint", 0 }, { "shadowAlpha", "Number", 1 }, { "blurX", "Number", 4 },
        { "blurY", "Number", 4 }, { "strength", "Number", 1 }, { "quality", "int", 1 },
        { "type", "String", "inner" }, { "knockout", "Boolean", false },
    },
    ColorMatrixFilter = { { "matrix", "object", NULL } },
}

local bridgeOf

-- Each class gets its own constructor, which keeps its list of fields: the fields can't be read
-- from the object, whose class may be a script's subclass.
function bridgeOf(fields)
    local slots = {}
    for _, field in ipairs(fields) do
        slots[field[1]] = { field[2], field[3] }
    end
    local function init(this, ...)
        for i, field in ipairs(fields) do
            local value = select(i, ...)
            if value ~= nil then
                this[field[1]] = value
            end
        end
    end
    return { slots = slots, init = init }
end

for name, fields in pairs(FILTERS) do
    Bridge[name] = bridgeOf(fields)
end

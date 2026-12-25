-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.geom.ColorTransform: a color goes to color * multiplier + offset, from 0 to 255.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/geom/ColorTransform.html
ColorTransform = {}

local floor = math.floor

local NULL = AVMValues.NULL

local geom = AVMNatives.package("flash.geom")

-- in the order of the colors of a node
local COLOR_FIELDS = {
    "redMultiplier", "greenMultiplier", "blueMultiplier", "alphaMultiplier",
    "redOffset", "greenOffset", "blueOffset", "alphaOffset",
}

local methods, getters, setters = {}, {}, {}

local init

-- The multipliers start as 1 and the offsets as 0.
local slots = {}
for i, field in ipairs(COLOR_FIELDS) do
    slots[field] = { "Number", i <= 4 and 1 or 0 }
end

-- A ColorTransform for a script, from the color of a node: 4 factors and then 4 offsets from 0 to
-- 1, or nil when they change nothing. The offsets of the object go to 255.
function ColorTransform.of(plain)
    plain = plain or { 1, 1, 1, 1, 0, 0, 0, 0 }
    return AVMClass.construct(geom.ColorTransform, plain[1], plain[2], plain[3], plain[4],
        plain[5] * 255, plain[6] * 255, plain[7] * 255, plain[8] * 255)
end

-- The other way: what a node keeps of the ColorTransform of a script, nil for null too.
function ColorTransform.plain(object)
    if object == nil or object == NULL then
        return nil
    end
    local plain, changes = {}, false
    for i = 1, 4 do
        plain[i] = object[COLOR_FIELDS[i]]
        changes = changes or plain[i] ~= 1
    end
    for i = 5, 8 do
        plain[i] = object[COLOR_FIELDS[i]] / 255
        changes = changes or plain[i] ~= 0
    end
    return changes and plain or nil
end

-- 0xRRGGBB of the offsets. Writing it paints everything in that color, whatever it had.
function getters.color(this)
    return AVMValues.uint(this.redOffset % 256 * 65536 + this.greenOffset % 256 * 256
        + this.blueOffset % 256)
end

function setters.color(this, value)
    this.redMultiplier, this.greenMultiplier, this.blueMultiplier = 0, 0, 0
    value = AVMValues.uint(value)
    this.redOffset = floor(value / 65536) % 256
    this.greenOffset = floor(value / 256) % 256
    this.blueOffset = value % 256
end

-- `other` and then this one.
function methods.concat(this, other)
    for i = 1, 4 do
        local factor, offset = COLOR_FIELDS[i], COLOR_FIELDS[i + 4]
        this[offset] = this[offset] + this[factor] * other[offset]
        this[factor] = this[factor] * other[factor]
    end
end

function methods.toString(this)
    local parts = {}
    for i, field in ipairs(COLOR_FIELDS) do
        parts[i] = field .. "=" .. AVMValues.text(this[field])
    end
    return "(" .. table.concat(parts, ", ") .. ")"
end

-- The arguments come in the order of COLOR_FIELDS.
function init(this, ...)
    for i, field in ipairs(COLOR_FIELDS) do
        local value = select(i, ...)
        if value ~= nil then
            this[field] = AVMValues.number(value)
        end
    end
end

Bridge.ColorTransform = {
    slots = slots,
    init = init,
    methods = methods,
    getters = getters,
    setters = setters,
}

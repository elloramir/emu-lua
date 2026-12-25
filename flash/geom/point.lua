-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.geom.Point
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/geom/Point.html
Point = {}

local number = AVMValues.number

local geom = AVMNatives.package("flash.geom")

local methods, getters, statics = {}, {}, {}

local init

-- A Point for a script.
function Point.of(x, y)
    return AVMClass.construct(geom.Point, x, y)
end

function getters.length(this)
    return math.sqrt(this.x * this.x + this.y * this.y)
end

function methods.clone(this)
    return Point.of(this.x, this.y)
end

function methods.add(this, other)
    return Point.of(this.x + other.x, this.y + other.y)
end

function methods.subtract(this, other)
    return Point.of(this.x - other.x, this.y - other.y)
end

function methods.equals(this, other)
    return this.x == other.x and this.y == other.y
end

function methods.offset(this, dx, dy)
    this.x, this.y = this.x + dx, this.y + dy
end

function methods.setTo(this, x, y)
    this.x, this.y = x, y
end

function methods.copyFrom(this, other)
    this.x, this.y = other.x, other.y
end

-- The same direction, `thickness` long.
function methods.normalize(this, thickness)
    local length = math.sqrt(this.x * this.x + this.y * this.y)
    if length > 0 then
        this.x, this.y = this.x / length * thickness, this.y / length * thickness
    end
end

function methods.toString(this)
    return "(x=" .. AVMValues.text(this.x) .. ", y=" .. AVMValues.text(this.y) .. ")"
end

function statics.distance(_, from, to)
    local dx, dy = to.x - from.x, to.y - from.y
    return math.sqrt(dx * dx + dy * dy)
end

-- `part` goes the other way around: 1 is `from` and 0 is `to`.
function statics.interpolate(_, from, to, part)
    return Point.of(to.x + part * (from.x - to.x), to.y + part * (from.y - to.y))
end

-- `angle` in radians.
function statics.polar(_, length, angle)
    return Point.of(length * math.cos(angle), length * math.sin(angle))
end

function init(this, x, y)
    this.x, this.y = number(x or 0), number(y or 0)
end

Bridge.Point = {
    slots = { x = { "Number", 0 }, y = { "Number", 0 } },
    init = init,
    methods = methods,
    getters = getters,
    statics = statics,
}

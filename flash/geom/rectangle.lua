-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.geom.Rectangle
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/geom/Rectangle.html
Rectangle = {}

local min, max = math.min, math.max

local NULL = AVMValues.NULL
local number, text = AVMValues.number, AVMValues.text

local geom = AVMNatives.package("flash.geom")

local methods, getters, setters = {}, {}, {}

local init, overlap

-- A Rectangle for a script, from two corners. Without them (the box of something empty) it is all
-- 0.
function Rectangle.of(x0, y0, x1, y1)
    if not x0 then
        return AVMClass.construct(geom.Rectangle, 0, 0, 0, 0)
    end
    return AVMClass.construct(geom.Rectangle, x0, y0, x1 - x0, y1 - y0)
end

-- What a node keeps of the Rectangle of a script, nil for null.
function Rectangle.plain(object)
    if object == nil or object == NULL then
        return nil
    end
    return { x = object.x, y = object.y, width = object.width, height = object.height }
end

-- The sides. Moving the left or the top one leaves the opposite side where it is.

function getters.left(this)
    return this.x
end

function setters.left(this, value)
    this.width, this.x = this.width + this.x - value, value
end

function getters.top(this)
    return this.y
end

function setters.top(this, value)
    this.height, this.y = this.height + this.y - value, value
end

function getters.right(this)
    return this.x + this.width
end

function setters.right(this, value)
    this.width = value - this.x
end

function getters.bottom(this)
    return this.y + this.height
end

function setters.bottom(this, value)
    this.height = value - this.y
end

-- The corners and the size, as points.

function getters.topLeft(this)
    return Point.of(this.x, this.y)
end

function setters.topLeft(this, value)
    this.width, this.x = this.width + this.x - value.x, value.x
    this.height, this.y = this.height + this.y - value.y, value.y
end

function getters.bottomRight(this)
    return Point.of(this.x + this.width, this.y + this.height)
end

function setters.bottomRight(this, value)
    this.width, this.height = value.x - this.x, value.y - this.y
end

function getters.size(this)
    return Point.of(this.width, this.height)
end

function setters.size(this, value)
    this.width, this.height = value.x, value.y
end

-- The right and the bottom sides are already out of it.
function methods.contains(this, x, y)
    return x >= this.x and x < this.x + this.width
        and y >= this.y and y < this.y + this.height
end

function methods.containsPoint(this, point)
    return this:contains(point.x, point.y)
end

function methods.containsRect(this, other)
    return other.x >= this.x and other.y >= this.y
        and other.x + other.width <= this.x + this.width
        and other.y + other.height <= this.y + this.height
end

function methods.equals(this, other)
    return this.x == other.x and this.y == other.y
        and this.width == other.width and this.height == other.height
end

function methods.isEmpty(this)
    return this.width <= 0 or this.height <= 0
end

function methods.intersects(this, other)
    local x0, x1 = overlap(this.x, this.width, other.x, other.width)
    local y0, y1 = overlap(this.y, this.height, other.y, other.height)
    return x1 > x0 and y1 > y0
end

-- An empty one at 0, 0 when they do not touch.
function methods.intersection(this, other)
    local x0, x1 = overlap(this.x, this.width, other.x, other.width)
    local y0, y1 = overlap(this.y, this.height, other.y, other.height)
    if x1 <= x0 or y1 <= y0 then
        return Rectangle.of(nil)
    end
    return Rectangle.of(x0, y0, x1, y1)
end

-- An empty one adds nothing, wherever it is.
function methods.union(this, other)
    if this:isEmpty() then
        return other:clone()
    elseif other:isEmpty() then
        return this:clone()
    end
    return Rectangle.of(min(this.x, other.x), min(this.y, other.y),
        max(this.x + this.width, other.x + other.width),
        max(this.y + this.height, other.y + other.height))
end

-- By dx and dy to each side.
function methods.inflate(this, dx, dy)
    this.x, this.width = this.x - dx, this.width + 2 * dx
    this.y, this.height = this.y - dy, this.height + 2 * dy
end

function methods.offset(this, dx, dy)
    this.x, this.y = this.x + dx, this.y + dy
end

function methods.setEmpty(this)
    this.x, this.y, this.width, this.height = 0, 0, 0, 0
end

function methods.setTo(this, x, y, width, height)
    this.x, this.y, this.width, this.height = x, y, width, height
end

function methods.copyFrom(this, other)
    this.x, this.y, this.width, this.height = other.x, other.y, other.width, other.height
end

function methods.clone(this)
    return AVMClass.construct(geom.Rectangle, this.x, this.y, this.width, this.height)
end

function methods.toString(this)
    return "(x=" .. text(this.x) .. ", y=" .. text(this.y) .. ", w=" .. text(this.width)
        .. ", h=" .. text(this.height) .. ")"
end

-- What two spans have in common: where it starts and ends. The end comes first when it is nothing.
function overlap(start, size, otherStart, otherSize)
    return max(start, otherStart), min(start + size, otherStart + otherSize)
end

function init(this, x, y, width, height)
    this.x, this.y = number(x or 0), number(y or 0)
    this.width, this.height = number(width or 0), number(height or 0)
end

Bridge.Rectangle = {
    slots = {
        x = { "Number", 0 }, y = { "Number", 0 },
        width = { "Number", 0 }, height = { "Number", 0 },
    },
    init = init,
    methods = methods,
    getters = getters,
    setters = setters,
}

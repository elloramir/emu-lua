-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.geom.PerspectiveProjection: how far things look by their z. Nothing is drawn with it, but
-- scripts do their own perspective from its numbers. `__projection` is { angle, x, y, width },
-- shared with the node it is of when it comes from a Transform.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/geom/PerspectiveProjection.html
-- https://github.com/ruffle-rs/ruffle/blob/master/render/src/perspective_projection.rs
PerspectiveProjection = {}

local rawget, rawset = rawget, rawset

local number = AVMValues.number

local getters, setters = {}, {}

local allocate

-- What `__projection` starts with, in Flash too: `angle` in degrees, the center, and the
-- `width` in pixels that is seen in the angle.
function PerspectiveProjection.default()
    return { angle = 55, x = 250, y = 250, width = 500 }
end

function getters.fieldOfView(this)
    return rawget(this, "__projection").angle
end

function setters.fieldOfView(this, value)
    value = number(value)
    if not (value > 0 and value < 180) then
        AVMRuntime.throw("ArgumentError", 2182, "Invalid fieldOfView value.  "
            .. "The value must be greater than 0 and less than 180.")
    end
    rawget(this, "__projection").angle = value
end

-- The same as the angle, said in pixels: how far the eye is from a screen whose `width` fills it.
function getters.focalLength(this)
    local projection = rawget(this, "__projection")
    return projection.width / 2 / math.tan(math.rad(projection.angle) / 2)
end

function setters.focalLength(this, value)
    value = number(value)
    if not (value > 0) then
        AVMRuntime.throw("ArgumentError", 2186, "Invalid focalLength "
            .. AVMValues.text(value) .. ".")
    end
    local projection = rawget(this, "__projection")
    projection.angle = math.deg(math.atan(projection.width / 2 / value)) * 2
end

function getters.projectionCenter(this)
    local projection = rawget(this, "__projection")
    return Point.of(projection.x, projection.y)
end

function setters.projectionCenter(this, value)
    local projection = rawget(this, "__projection")
    projection.x, projection.y = number(value.x), number(value.y)
end

function allocate(this)
    rawset(this, "__projection", PerspectiveProjection.default())
end

Bridge.PerspectiveProjection = {
    allocate = allocate,
    getters = getters,
    setters = setters,
}

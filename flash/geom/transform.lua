-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.geom.Transform: what displayObject.transform gives. It reads and writes the node of the
-- object it is of, which it has in its own `__node`.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/geom/Transform.html
local rawget, rawset = rawget, rawset

local NULL = AVMValues.NULL

local geom = AVMNatives.package("flash.geom")

local getters, setters = {}, {}

local init, projectionOf

function getters.matrix(this)
    local m = rawget(this, "__node").matrix
    return Matrix.of(m.a, m.b, m.c, m.d, m.tx, m.ty)
end

-- Null, which is for the ones with a matrix3D, changes nothing.
function setters.matrix(this, value)
    local matrix = Matrix.plain(value)
    if matrix then
        local node = rawget(this, "__node")
        node.isMoved = true
        node:setMatrix(matrix)
    end
end

function getters.matrix3D()
    return NULL
end

function setters.matrix3D()
end

function getters.concatenatedMatrix(this)
    return Matrix.of(rawget(this, "__node"):worldAffine())
end

function getters.colorTransform(this)
    return ColorTransform.of(rawget(this, "__node").colorTransform)
end

function setters.colorTransform(this, value)
    local node = rawget(this, "__node")
    node.isMoved = true
    node:setColor(ColorTransform.plain(value))
end

-- Its own and then those of everything above it.
function getters.concatenatedColorTransform(this)
    local node = rawget(this, "__node")
    local total = ColorTransform.of(node.colorTransform)
    node = node.parent
    while node do
        local above = ColorTransform.of(node.colorTransform)
        above:concat(total)
        total = above
        node = node.parent
    end
    return total
end

function getters.pixelBounds(this)
    return Rectangle.of(rawget(this, "__node"):boundsIn(nil))
end

function getters.perspectiveProjection(this)
    local node = rawget(this, "__node")
    node.projection = node.projection or projectionOf(node)
    if not node.projection then
        return NULL
    end
    local object = AVMClass.construct(geom.PerspectiveProjection)
    rawset(object, "__projection", node.projection)
    return object
end

-- The node gets a copy: what is changed later in `value` does not reach it.
function setters.perspectiveProjection(this, value)
    local node = rawget(this, "__node")
    local from = value ~= nil and value ~= NULL and rawget(value, "__projection")
    if not from then
        node.projection = nil
        return
    end
    node.projection = {
        angle = from.angle, x = from.x, y = from.y, width = Player.stage.stageWidth,
    }
end

-- What a node has that nobody gave it: only the stage and the main timeline of a file have one, and
-- the timeline looks at the middle of its file.
function projectionOf(node)
    if node.kind == "stage" then
        return PerspectiveProjection.default()
    end
    if not node.isRoot then
        return nil
    end
    local projection = PerspectiveProjection.default()
    local width, height = node.movie:size()
    projection.x, projection.y = width / 2, height / 2
    projection.width = Player.stage.stageWidth
    return projection
end

function init(this, object)
    rawset(this, "__node", Script.node(object))
end

Bridge.Transform = {
    init = init,
    getters = getters,
    setters = setters,
}

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Where a node is and how big: more methods of DisplayObject (flash/display/displayobject.lua), for
-- its position, rotation, scale and size, for its boxes, and for the ways between its coordinates
-- and those of others.
--
-- The matrix says all of the place. Rotation and scale are read from it and also remembered
-- (`turn`), as a matrix does not tell a flip from a turn.
-- Reference: https://github.com/ruffle-rs/ruffle/blob/master/core/src/display_object.rs

local turnOf, setTurn, stretched

-- The matrix, as six numbers.
function DisplayObject:affine()
    local m = self.matrix
    return m.a, m.b, m.c, m.d, m.tx, m.ty
end

function DisplayObject:setPosition(x, y)
    local m = self.matrix
    local isNaN = x ~= x or y ~= y
    if isNaN or (m.tx == x and m.ty == y) then
        return
    end
    local turn = self.turn
    self:setMatrix({ a = m.a, b = m.b, c = m.c, d = m.d, tx = x, ty = y })
    self.turn = turn -- a move leaves it as it was
end

-- In degrees.
function DisplayObject:rotation()
    return math.deg(turnOf(self).rotation)
end

function DisplayObject:scaleX()
    return turnOf(self).scaleX
end

function DisplayObject:scaleY()
    return turnOf(self).scaleY
end

function DisplayObject:setRotation(degrees)
    if not DisplayObject.isNumber(degrees) then
        return
    end
    -- from -180 to 180
    degrees = (degrees + 180) % 360 - 180
    local turn = turnOf(self)
    setTurn(self, math.rad(degrees), turn.scaleX, turn.scaleY, turn.skew)
end

function DisplayObject:setScale(scaleX, scaleY)
    local turn = turnOf(self)
    scaleX = DisplayObject.isNumber(scaleX) and scaleX or 0
    scaleY = DisplayObject.isNumber(scaleY) and scaleY or 0
    setTurn(self, turn.rotation, scaleX, scaleY, turn.skew)
end

-- The width and the height are those of its box in the parent.
function DisplayObject:width()
    local x0, _, x1 = self:parentBounds()
    return x0 and x1 - x0 or 0
end

function DisplayObject:height()
    local x0, y0, _, y1 = self:parentBounds()
    return x0 and y1 - y0 or 0
end

-- Writing them changes the scales.
function DisplayObject:setWidth(value)
    local x0, y0, x1, y1 = self:bounds()
    if not x0 then
        self:setScale(0, 0)
        return
    end
    local turn = turnOf(self)
    local scaleX, scaleY =
        stretched(value, x1 - x0, y1 - y0, turn.rotation, turn.scaleX, turn.scaleY)
    self:setScale(scaleX, scaleY)
end

function DisplayObject:setHeight(value)
    local x0, y0, x1, y1 = self:bounds()
    if not x0 then
        self:setScale(0, 0)
        return
    end
    local turn = turnOf(self)
    local scaleY, scaleX =
        stretched(value, y1 - y0, x1 - x0, turn.rotation, turn.scaleY, turn.scaleX)
    self:setScale(scaleX, scaleY)
end

-- The box of the content in the node's own coordinates, nil when empty. `contentBounds` is what
-- each kind has.
function DisplayObject:bounds()
    local box = self.box
    if box == nil then
        local x0, y0, x1, y1 = self:contentBounds()
        box = x0 and { x0, y0, x1, y1 } or false
        self.box = box
    end
    if not box then
        return nil
    end
    return box[1], box[2], box[3], box[4]
end

function DisplayObject:contentBounds()
    return nil
end

-- The same box in the coordinates of the parent.
function DisplayObject:parentBounds()
    local rect = self.scrollRect
    if rect then
        return Bounds.transform(0, 0, rect.width, rect.height, self:affine())
    end
    local x0, y0, x1, y1 = self:bounds()
    return Bounds.transform(x0, y0, x1, y1, self:affine())
end

-- The same in the coordinates of any other node, or of the stage for nil.
function DisplayObject:boundsIn(other)
    local x0, y0, x1, y1 = self:bounds()
    return Bounds.transform(x0, y0, x1, y1, self:affineTo(other))
end

-- Whether the point x, y of its own coordinates is on what it draws. Here, in its box: the kinds
-- that know more look closer.
function DisplayObject:contains(x, y)
    local x0, y0, x1, y1 = self:bounds()
    return x0 ~= nil and x >= x0 and x <= x1 and y >= y0 and y <= y1
end

-- Whether a point of the stage is on what it draws, or only in its box without `isExact`.
function DisplayObject:hitTestPoint(x, y, isExact)
    if isExact then
        return self:contains(self:globalToLocal(x, y))
    end
    local x0, y0, x1, y1 = self:boundsIn(nil)
    return x0 ~= nil and x >= x0 and x <= x1 and y >= y0 and y <= y1
end

-- The matrix from here to the stage.
function DisplayObject:worldAffine()
    local a, b, c, d, tx, ty = self:affine()
    local node = self.parent
    while node do
        local m, rect = node.matrix, node.scrollRect
        if rect then
            tx, ty = tx - rect.x, ty - rect.y
        end
        a, b, c, d, tx, ty =
            m.a * a + m.c * b, m.b * a + m.d * b,
            m.a * c + m.c * d, m.b * c + m.d * d,
            m.a * tx + m.c * ty + m.tx, m.b * tx + m.d * ty + m.ty
        node = node.parent
    end
    return a, b, c, d, tx, ty
end

-- The matrix from here to the coordinates of `other`, or of the stage for nil.
function DisplayObject:affineTo(other)
    if other == self then
        return 1, 0, 0, 1, 0, 0
    end
    if other == self.parent and other then
        return self:affine()
    end
    local a, b, c, d, tx, ty = self:worldAffine()
    if not other then
        return a, b, c, d, tx, ty
    end

    -- to the stage, and from there by the inverse of the matrix of the other
    local oa, ob, oc, od, otx, oty = other:worldAffine()
    local ia, ib, ic, id = Affine.inverse(oa, ob, oc, od, otx, oty)
    if not ia then
        return 0, 0, 0, 0, 0, 0
    end
    tx, ty = tx - otx, ty - oty
    tx, ty = ia * tx + ic * ty, ib * tx + id * ty

    -- the scroll of the other moves what is in it, but its coordinates are those of its children
    local rect = other.scrollRect
    if rect then
        tx, ty = tx + rect.x, ty + rect.y
    end
    return ia * a + ic * b, ib * a + id * b, ia * c + ic * d, ib * c + id * d, tx, ty
end

-- A point of the stage -> of the node's own coordinates, and back.
function DisplayObject:globalToLocal(x, y)
    local a, b, c, d, tx, ty = self:worldAffine()
    x, y = Affine.toLocal(a, b, c, d, tx, ty, x, y)
    if not x then
        return 0, 0
    end
    return x, y
end

function DisplayObject:localToGlobal(x, y)
    local a, b, c, d, tx, ty = self:worldAffine()
    return a * x + c * y + tx, b * x + d * y + ty
end

-- A point of the parent's coordinates -> of its own. Nil when its matrix makes it flat.
function DisplayObject:fromParent(x, y)
    local m = self.matrix
    return Affine.toLocal(m.a, m.b, m.c, m.d, m.tx, m.ty, x, y)
end

-- { rotation, scaleX, scaleY, skew }: the angle of the x axis in radians, how long each axis is,
-- and how much more than the x axis the y axis is turned.
function turnOf(node)
    local turn = node.turn
    if not turn then
        local m = node.matrix
        local rotationX, rotationY = math.atan2(m.b, m.a), math.atan2(-m.c, m.d)
        turn = {
            rotation = rotationX,
            scaleX = math.sqrt(m.a * m.a + m.b * m.b),
            scaleY = math.sqrt(m.c * m.c + m.d * m.d),
            skew = rotationY - rotationX,
        }
        node.turn = turn
    end
    return turn
end

function setTurn(node, rotation, scaleX, scaleY, skew)
    local m = node.matrix
    local lean = rotation + skew
    node:setMatrix({
        a = math.cos(rotation) * scaleX, b = math.sin(rotation) * scaleX,
        c = -math.sin(lean) * scaleY,    d = math.cos(lean) * scaleY,
        tx = m.tx, ty = m.ty,
    })
    node.turn = { rotation = rotation, scaleX = scaleX, scaleY = scaleY, skew = skew }
end

-- The scales that make one side of the box in the parent `value` long: that of the side, and that
-- of the other side. `size` and `otherSize` are the sides of the content, `scale` and `otherScale`
-- what they are scaled by now.
--
-- For what is turned, both change. The formula has no derivation: it was found by trial by the
-- authors of Ruffle (`set_width` in the reference).
function stretched(value, size, otherSize, rotation, scale, otherScale)
    local cos, sin = math.abs(math.cos(rotation)), math.abs(math.sin(rotation))
    local target, otherTarget = value / size, value / otherSize
    if sin == 0 then
        return size ~= 0 and target or 0, otherScale
    end
    local ratio = otherSize / size
    return ratio * (cos * target + sin * otherTarget) / ((cos + ratio * sin) * (ratio * cos + sin)),
        (sin * scale + ratio * cos * otherScale) / (ratio * cos + sin)
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.geom.Matrix. A point x, y goes to a * x + c * y + tx, b * x + d * y + ty.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/geom/Matrix.html
Matrix = {}

Matrix.GRADIENT_SIZE = 1638.4 -- pixels of the side of the square every gradient is made in

local NULL = AVMValues.NULL
local number, text = AVMValues.number, AVMValues.text

local geom = AVMNatives.package("flash.geom")

local methods = {}

local init, set, multiply

-- A Matrix for a script.
function Matrix.of(a, b, c, d, tx, ty)
    return AVMClass.construct(geom.Matrix, a, b, c, d, tx, ty)
end

-- What a node keeps of the Matrix of a script, nil for null.
function Matrix.plain(object)
    if object == nil or object == NULL then
        return nil
    end
    return {
        a = object.a, b = object.b, c = object.c, d = object.d, tx = object.tx, ty = object.ty,
    }
end

function methods.clone(this)
    return Matrix.of(this.a, this.b, this.c, this.d, this.tx, this.ty)
end

function methods.setTo(this, ...)
    set(this, ...)
end

function methods.copyFrom(this, other)
    set(this, other.a, other.b, other.c, other.d, other.tx, other.ty)
end

function methods.identity(this)
    set(this, 1, 0, 0, 1, 0, 0)
end

-- Each of these comes after what the matrix already does.

function methods.concat(this, other)
    multiply(this, other.a, other.b, other.c, other.d, other.tx, other.ty)
end

function methods.scale(this, x, y)
    multiply(this, x, 0, 0, y, 0, 0)
end

-- `angle` in radians.
function methods.rotate(this, angle)
    local cos, sin = math.cos(angle), math.sin(angle)
    multiply(this, cos, sin, -sin, cos, 0, 0)
end

function methods.translate(this, x, y)
    this.tx, this.ty = this.tx + x, this.ty + y
end

-- One that flattens everything has no way back: it becomes all 0, with its place turned around.
function methods.invert(this)
    local a, b, c, d, tx, ty = Affine.inverse(this.a, this.b, this.c, this.d, this.tx, this.ty)
    if not a then
        a, b, c, d, tx, ty = 0, 0, 0, 0, -this.tx, -this.ty
    end
    set(this, a, b, c, d, tx, ty)
end

function methods.createBox(this, scaleX, scaleY, rotation, tx, ty)
    set(this, 1, 0, 0, 1, 0, 0)
    this:rotate(rotation or 0)
    this:scale(scaleX, scaleY)
    this:translate(tx or 0, ty or 0)
end

-- The matrix that makes a gradient `width` by `height`, with its corner at tx, ty: it is made in a
-- square with 0, 0 in the middle.
function methods.createGradientBox(this, width, height, rotation, tx, ty)
    this:createBox(width / Matrix.GRADIENT_SIZE, height / Matrix.GRADIENT_SIZE, rotation or 0,
        (tx or 0) + width / 2, (ty or 0) + height / 2)
end

function methods.transformPoint(this, point)
    return Point.of(this.a * point.x + this.c * point.y + this.tx,
        this.b * point.x + this.d * point.y + this.ty)
end

-- For a distance: the matrix turns and stretches it, and moves nothing.
function methods.deltaTransformPoint(this, point)
    return Point.of(this.a * point.x + this.c * point.y,
        this.b * point.x + this.d * point.y)
end

function methods.toString(this)
    return "(a=" .. text(this.a) .. ", b=" .. text(this.b) .. ", c=" .. text(this.c)
        .. ", d=" .. text(this.d) .. ", tx=" .. text(this.tx) .. ", ty=" .. text(this.ty) .. ")"
end

function set(matrix, a, b, c, d, tx, ty)
    matrix.a, matrix.b, matrix.c = number(a), number(b), number(c)
    matrix.d, matrix.tx, matrix.ty = number(d), number(tx), number(ty)
end

-- `matrix` and then the other one.
function multiply(matrix, a, b, c, d, tx, ty)
    local oa, ob, oc, od, otx, oty = matrix.a, matrix.b, matrix.c, matrix.d, matrix.tx, matrix.ty
    matrix.a, matrix.b = oa * a + ob * c, oa * b + ob * d
    matrix.c, matrix.d = oc * a + od * c, oc * b + od * d
    matrix.tx, matrix.ty = otx * a + oty * c + tx, otx * b + oty * d + ty
end

function init(this, a, b, c, d, tx, ty)
    set(this, a or 1, b or 0, c or 0, d or 1, tx or 0, ty or 0)
end

Bridge.Matrix = {
    slots = {
        a = { "Number", 1 }, b = { "Number", 0 }, c = { "Number", 0 }, d = { "Number", 1 },
        tx = { "Number", 0 }, ty = { "Number", 0 },
    },
    init = init,
    methods = methods,
}

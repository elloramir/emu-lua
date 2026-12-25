-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- 2D affine matrices, given as their numbers:
--   x' = a*x + c*y + tx
--   y' = b*x + d*y + ty
-- Nothing here makes a table: it is for code that runs for every object of a frame. The names are
-- the fields of a Matrix of Flash
-- (https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/geom/Matrix.html).
Affine = {}

local sqrt  = math.sqrt
local atan2 = math.atan2
local pi    = math.pi
local cos   = math.cos
local sin   = math.sin

-- The a, b, c, d at `t` (0 to 1) of the way from the first four to the last ones: each axis turns
-- and grows by itself. Mixing the numbers would shrink what rotates.
function Affine.mix(a0, b0, c0, d0, a1, b1, c1, d1, t)
    local angleX, angleY = atan2(b0, a0), atan2(c0, d0)
    angleX = angleX + Affine.shortTurn(atan2(b1, a1) - angleX) * t
    angleY = angleY + Affine.shortTurn(atan2(c1, d1) - angleY) * t
    local sizeX, toX = sqrt(a0 * a0 + b0 * b0), sqrt(a1 * a1 + b1 * b1)
    local sizeY, toY = sqrt(c0 * c0 + d0 * d0), sqrt(c1 * c1 + d1 * d1)
    sizeX, sizeY = sizeX + (toX - sizeX) * t, sizeY + (toY - sizeY) * t
    return cos(angleX) * sizeX, sin(angleX) * sizeX, sin(angleY) * sizeY, cos(angleY) * sizeY
end

-- The same angle, from -pi to pi: the short way around.
function Affine.shortTurn(angle)
    return (angle + pi) % (2 * pi) - pi
end

-- The matrix that undoes this one. Nil when there is none, as this one flattens everything.
function Affine.inverse(a, b, c, d, tx, ty)
    local determinant = a * d - b * c
    if determinant == 0 then
        return nil
    end
    return d / determinant, -b / determinant, -c / determinant, a / determinant,
        (c * ty - d * tx) / determinant, (b * tx - a * ty) / determinant
end

-- The point that the matrix takes to x, y, or nil. The same as by the inverse, but for the last
-- bits: here it divides only once.
function Affine.toLocal(a, b, c, d, tx, ty, x, y)
    local determinant = a * d - b * c
    if determinant == 0 then
        return nil
    end
    x, y = x - tx, y - ty
    return (d * x - c * y) / determinant, (a * y - b * x) / determinant
end

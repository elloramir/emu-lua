-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Axis-aligned boxes as four numbers x0, y0, x1, y1 (left, top, right, bottom).
-- An empty box is nil: a clip that shows nothing has no bounds.
Bounds = {}

-- The box that contains (x0..y1) after the matrix (a..ty) turned and moved it.
function Bounds.transform(x0, y0, x1, y1, a, b, c, d, tx, ty)
    if not x0 then
        return nil
    end

    -- a rotated box is no longer aligned to the axes: carry its corners and box them again
    local leftTopX, leftTopY = a * x0 + c * y0 + tx, b * x0 + d * y0 + ty
    local rightTopX, rightTopY = a * x1 + c * y0 + tx, b * x1 + d * y0 + ty
    local leftBottomX, leftBottomY = a * x0 + c * y1 + tx, b * x0 + d * y1 + ty
    local rightBottomX, rightBottomY = a * x1 + c * y1 + tx, b * x1 + d * y1 + ty

    return math.min(leftTopX, rightTopX, leftBottomX, rightBottomX),
           math.min(leftTopY, rightTopY, leftBottomY, rightBottomY),
           math.max(leftTopX, rightTopX, leftBottomX, rightBottomX),
           math.max(leftTopY, rightTopY, leftBottomY, rightBottomY)
end

-- The box that contains both. Either can be empty.
function Bounds.union(x0, y0, x1, y1, otherX0, otherY0, otherX1, otherY1)
    if not x0 then
        return otherX0, otherY0, otherX1, otherY1
    end
    if not otherX0 then
        return x0, y0, x1, y1
    end
    return math.min(x0, otherX0), math.min(y0, otherY0),
           math.max(x1, otherX1), math.max(y1, otherY1)
end

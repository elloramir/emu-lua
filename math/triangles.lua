-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Questions about the triangles of a shape (what GeometryCache:get gives).
Triangles = {}

-- A thin stroke still catches the pointer this far to each side, in units of the shape.
local MIN_SIDE = 0.5

local place, side

-- Whether x, y, in the units of the shape, is on one of its triangles.
function Triangles.contains(geometry, x, y)
    local vertices, indices = geometry.vertices, geometry.indices
    for i = 0, geometry.indexCount - 1, 3 do
        local ax, ay = place(vertices[indices[i]])
        local bx, by = place(vertices[indices[i + 1]])
        local cx, cy = place(vertices[indices[i + 2]])
        local first = side(ax, ay, bx, by, x, y)
        local second = side(bx, by, cx, cy, x, y)
        local third = side(cx, cy, ax, ay, x, y)

        -- on the same side of the three edges, or on them; a triangle with no area has no inside
        local isNegative = first < 0 or second < 0 or third < 0
        local isPositive = first > 0 or second > 0 or third > 0
        if not (isNegative and isPositive) and (isNegative or isPositive) then
            return true
        end
    end
    return false
end

-- A vertex on the side of a stroke is only on its line until the shader opens it.
function place(vertex)
    if vertex.paint ~= 0 then
        return vertex.x, vertex.y
    end
    local u, v = vertex.u, vertex.v
    local length = math.sqrt(u * u + v * v)
    if length > 0 and length < MIN_SIDE then
        u, v = u / length * MIN_SIDE, v / length * MIN_SIDE
    end
    return vertex.x + u, vertex.y + v
end

function side(ax, ay, bx, by, x, y)
    return (bx - ax) * (y - ay) - (by - ay) * (x - ax)
end

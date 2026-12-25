-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The scaling grid of Flash (scale9Grid): a sprite that has one keeps its corners at their size
-- when it is stretched, its edges grow along themselves and only the middle grows both ways. It is
-- how a frame drawn once in a swf serves for panels of any size.
-- The triangles of each shape are cut at the four lines of the grid, and their points moved so
-- that, after the matrix of the sprite stretched them, the corners are as they were.
-- Reference: chapter 4, "DefineScalingGrid", of
-- https://open-flash.github.io/mirrors/swf-spec-19.pdf
ScaleGrid = {}

local NEAR = 1e-4 -- a scale this close to 1 stretches nothing
local THIN = 1e-9 -- twice the area under which a piece is not kept

local axisOf, moved, bandOf, cutBelow, cutAbove, cross, sliceOf, addPiece
local isSide, pack

-- `geometry` of `shape` (see GeometryCache) as its parent, which has a scale9Grid, stretches it.
-- The last one is kept on the shape: a panel seldom changes its size.
function ScaleGrid.geometry(shape, geometry)
    local sprite = shape.parent
    local a, b, c, d = sprite:affine()
    local scaleX, scaleY = math.sqrt(a * a + b * b), math.sqrt(c * c + d * d)
    local kept = shape.sliced
    if kept and kept.source == geometry and kept.scaleX == scaleX and kept.scaleY == scaleY then
        return kept.result
    end

    kept = { source = geometry, scaleX = scaleX, scaleY = scaleY, result = geometry }
    shape.sliced = kept
    local x0, y0, x1, y1 = sprite:bounds()
    local own = shape.matrix
    local isTurned = own.b ~= 0 or own.c ~= 0
    if not x0 or isTurned then
        return geometry
    end
    local grid = sprite.scale9Grid
    local columns = axisOf(x0, grid[1], grid[3], x1, scaleX, own.a, own.tx)
    local rows = axisOf(y0, grid[2], grid[4], y1, scaleY, own.d, own.ty)
    if columns or rows then
        kept.result = sliceOf(geometry, columns or {}, rows or {})
    end
    return kept.result
end

-- The three bands of one direction, in the units of the shape: where each one ends, how much it is
-- stretched before the scale of the sprite, and what is added then. Nil when there is nothing to
-- keep, or no room for the two corners: it is stretched whole, as without a grid.
function axisOf(from, first, last, to, scale, ownScale, ownMove)
    local head, tail = first - from, to - last
    local middle = (to - from) * scale - head - tail
    local isStill = math.abs(scale - 1) < NEAR
    if isStill or middle <= 0 or last <= first or ownScale <= 0 then
        return nil
    end

    -- in the units of the sprite
    local grown = middle / (last - first) / scale
    local bands = {
        { stop = first,     factor = 1 / scale, add = from - from / scale },
        { stop = last,      factor = grown,     add = from + head / scale - first * grown },
        { stop = math.huge, factor = 1 / scale, add = to - to / scale },
    }

    -- in those of the shape
    for _, band in ipairs(bands) do
        band.stop = (band.stop - ownMove) / ownScale
        band.add = (band.add + ownMove * band.factor - ownMove) / ownScale
    end
    return bands
end

function moved(value, band)
    return band and value * band.factor + band.add or value
end

-- The geometry cut in the bands of both directions.
function sliceOf(geometry, columns, rows)
    local out = { vertices = {}, indices = {} }
    local vertices, indices = geometry.vertices, geometry.indices
    for i = 0, geometry.indexCount - 1, 3 do
        local triangle = {}
        for k = 0, 2 do
            local v = vertices[indices[i + k]]
            triangle[k + 1] = { v.x, v.y, v.u, v.v, v.r, v.g, v.b, v.a, paint = v.paint }
        end

        for column = 1, math.max(1, #columns) do
            local strip = bandOf(triangle, 1, columns, column)
            for row = 1, math.max(1, #rows) do
                addPiece(out, bandOf(strip, 2, rows, row), columns[column], rows[row])
            end
        end
    end
    return pack(out)
end

-- What of the polygon is in band `index` of the direction `axis` (1 is x, 2 is y).
function bandOf(polygon, axis, bands, index)
    if #bands == 0 then
        return polygon
    end
    if index > 1 then
        polygon = cutBelow(polygon, axis, bands[index - 1].stop)
    end
    if index < #bands then
        polygon = cutAbove(polygon, axis, bands[index].stop)
    end
    return polygon
end

-- Without what is before `line`.
function cutBelow(polygon, axis, line)
    local kept = {}
    for i, point in ipairs(polygon) do
        local following = polygon[i % #polygon + 1]
        if point[axis] >= line then
            kept[#kept + 1] = point
        end
        if (point[axis] < line) ~= (following[axis] < line) then
            kept[#kept + 1] = cross(point, following, axis, line)
        end
    end
    return kept
end

-- Without what is after it.
function cutAbove(polygon, axis, line)
    local kept = {}
    for i, point in ipairs(polygon) do
        local following = polygon[i % #polygon + 1]
        if point[axis] <= line then
            kept[#kept + 1] = point
        end
        if (point[axis] > line) ~= (following[axis] > line) then
            kept[#kept + 1] = cross(point, following, axis, line)
        end
    end
    return kept
end

-- The point of the edge that is on the line. Always counted from the same end, so that the two
-- triangles of an edge meet at the same point.
function cross(a, b, axis, line)
    if a[axis] > b[axis] then
        a, b = b, a
    end
    local part = (line - a[axis]) / (b[axis] - a[axis])
    local point = { paint = a.paint }
    for i = 1, 8 do
        point[i] = a[i] + (b[i] - a[i]) * part
    end
    point[axis] = line
    return point
end

-- Adds the polygon as triangles, moved to where its bands go.
function addPiece(out, polygon, column, row)
    if #polygon < 3 then
        return
    end
    local vertices, indices = out.vertices, out.indices
    local base = #vertices
    for _, point in ipairs(polygon) do
        local u, v = point[3], point[4]
        if point.paint == 0 then
            -- how far the side of a stroke is: it does not get thicker
            u = u * (column and column.factor or 1)
            v = v * (row and row.factor or 1)
        end
        vertices[#vertices + 1] = {
            moved(point[1], column), moved(point[2], row), u, v,
            point[5], point[6], point[7], point[8], paint = point.paint,
        }
    end
    for i = 2, #polygon - 1 do
        local a, b, c = vertices[base + 1], vertices[base + i], vertices[base + i + 1]
        local area = (b[1] - a[1]) * (c[2] - a[2]) - (c[1] - a[1]) * (b[2] - a[2])
        -- the two sides of a stroke are at the same place until the shader opens them
        local isStroke = isSide(a) or isSide(b) or isSide(c)
        if isStroke or math.abs(area) > THIN then
            indices[#indices + 1] = base
            indices[#indices + 1] = base + i - 1
            indices[#indices + 1] = base + i
        end
    end
end

-- Whether it is a point on the side of a stroke.
function isSide(point)
    return point.paint == 0 and (point[3] ~= 0 or point[4] ~= 0)
end

-- As GeometryCache gives one.
function pack(out)
    local count, indexCount = #out.vertices, #out.indices
    if indexCount == 0 then
        return false
    end
    local vertexData = love.data.newByteData(count * Vertex.SIZE)
    local vertices = Vertex.cast(vertexData)
    for i, point in ipairs(out.vertices) do
        local vertex = vertices[i - 1]
        vertex.x, vertex.y, vertex.u, vertex.v = point[1], point[2], point[3], point[4]
        vertex.inst, vertex.paint = 0, point.paint
        vertex.r, vertex.g = point[5] + 0.5, point[6] + 0.5
        vertex.b, vertex.a = point[7] + 0.5, point[8] + 0.5
    end

    local indexData = Vertex.packIndices(out.indices)
    return {
        vertices = vertices,
        count = count,
        indices = Vertex.castIndices(indexData),
        indexCount = indexCount,
        vertexData = vertexData,
        indexData = indexData,
    }
end

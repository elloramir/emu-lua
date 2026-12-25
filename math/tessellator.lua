-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Turns a parsed SWF shape (swf/shape.lua) into indexed triangles. Pure Lua, runs in the workers.
-- Fills: Rings makes polygons of the edges and Earcut cuts them in triangles.
-- Strokes: two quads for each segment, and a bevel where two of them meet. A vertex of a stroke
-- stays on the line, and its u, v say how far to its side it goes: the shader opens them, because
-- only it knows how big a pixel is (as in Flash, no line is thinner than one).
--
-- Tessellator.shape(shape) takes a shape, or { parts = shapes } from back to front, and returns:
--   vertices   flat, STRIDE numbers each: x, y, u, v, paint, r, g, b, a
--   count      how many vertices
--   indices    three a triangle, from 0
--   paints     the gradients and bitmaps the shape uses:
--                { kind = "linear" | "radial", stops = { ratio, r, g, b, a, ratio, ... } }
--                { kind = "bitmap", id = character, repeating = boolean }
-- The `paint` of a vertex is its place in `paints`, or 0 for the solid color of the vertex.
-- Reference: SWF File Format Specification 19, chapters 6 and 7, "Shapes" and "Gradients"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
Tessellator = {}

Tessellator.STRIDE = 9

-- The gradient square goes from -16384 to 16384 twips.
local TWIPS = 20 -- in a pixel
local GRADIENT_HALF_SIDE = 16384 / TWIPS
local MIN_STROKE = 0.05 -- units of the shape: a line with no width still needs a side to open to
local WHITE = { 1, 1, 1, 1 } -- color of the vertices of a gradient or a bitmap

local addFill, addPaint, gradientStops, inverse, addPolygon, placeInPaint
local addStroke, penOf, addPolyline, addSegment, addBevel, addSide, addVertex, addTriangles

function Tessellator.shape(shape)
    local out = { vertices = {}, indices = {}, paints = {}, count = 0 }
    for _, part in ipairs(shape.parts or { shape }) do
        for _, style in ipairs(part.fills) do
            addFill(out, style)
        end
        for _, line in ipairs(part.lines) do
            addStroke(out, line)
        end
    end
    return out
end

function addFill(out, style)
    local paint, toPaint = addPaint(out, style)
    if not paint then
        return
    end
    local color = WHITE
    if style.kind == "solid" then
        color = style.color
    end

    for _, polygon in ipairs(Rings.group(Rings.chain(style.edges))) do
        addPolygon(out, polygon, paint, toPaint, color)
    end
end

-- The number of the paint of a fill, and the matrix from the shape to the space of that paint (nil
-- for a solid color). Nothing when the matrix flattens the paint to a line.
function addPaint(out, style)
    if style.kind ~= "linear" and style.kind ~= "radial" and style.kind ~= "bitmap" then
        return 0, nil
    end

    -- the paint and its space, by kind
    local paint, toPaint
    if style.kind == "bitmap" then
        paint = { kind = "bitmap", id = style.id, repeating = style.repeating }
        toPaint = inverse(style.matrix, 1 / TWIPS, 1) -- the matrix goes from pixels to twips
    else
        paint = { kind = style.kind, stops = gradientStops(style.stops) }
        toPaint = inverse(style.matrix, 1, GRADIENT_HALF_SIDE)
    end

    -- a flattened paint is listed too, though no vertex uses it: GeometryCache puts all of `paints`
    -- in the atlas, and to leave one out would move the others in it
    out.paints[#out.paints + 1] = paint
    if not toPaint then
        return nil, nil
    end
    return #out.paints, toPaint
end

function gradientStops(stops)
    local flat = {}
    for _, stop in ipairs(stops) do
        flat[#flat + 1] = stop.ratio
        for channel = 1, 4 do
            flat[#flat + 1] = stop.color[channel]
        end
    end
    return flat
end

-- The inverse of `matrix` with its a, b, c, d times `scale`, divided by `unit`. nil when it has
-- none. It is not Affine.inverse, which divides where this multiplies by 1 / det: the last bits of
-- the vertices would change. The answer is used as a*(x - tx) + c*(y - ty), so its tx, ty are those
-- of `matrix`.
function inverse(matrix, scale, unit)
    local a, b = matrix.a * scale, matrix.b * scale
    local c, d = matrix.c * scale, matrix.d * scale
    local det = a * d - b * c
    if det == 0 then
        return nil
    end
    local k = 1 / (det * unit)
    return { a = d * k, b = -b * k, c = -c * k, d = a * k, tx = matrix.tx, ty = matrix.ty }
end

function addPolygon(out, polygon, paint, toPaint, color)
    local points = polygon.points
    local triangles = Earcut.triangulate(points, polygon.holes)
    if #triangles == 0 then
        return
    end

    -- the vertices, with their place in the paint
    local base = out.count
    for k = 1, #points, 2 do
        local x, y = points[k], points[k + 1]
        local u, v = 0, 0
        if toPaint then
            u, v = placeInPaint(toPaint, x, y)
        end
        addVertex(out, x, y, u, v, paint, color)
    end

    -- the triangles: Earcut counts the points of the polygon from 1
    local indices = out.indices
    local n = #indices
    for i = 1, #triangles do
        indices[n + i] = base + triangles[i] - 1
    end
end

-- Where the point x, y of the shape is in the space of a paint, by the matrix of addPaint.
function placeInPaint(toPaint, x, y)
    local dx, dy = x - toPaint.tx, y - toPaint.ty
    return toPaint.a * dx + toPaint.c * dy, toPaint.b * dx + toPaint.d * dy
end

function addStroke(out, line)
    local pen = penOf(out, line)
    for _, points in ipairs(line.polys) do
        addPolyline(out, points, pen)
    end
end

-- What a line is drawn with: { halfWidth, color, paint, toPaint }, the last two (see addPaint) only
-- when it is painted with a gradient or a bitmap.
function penOf(out, line)
    local pen = { halfWidth = math.max(line.width, MIN_STROKE) / 2, color = line.color }
    if line.fill then
        local paint, toPaint = addPaint(out, line.fill)
        if toPaint then
            pen.color, pen.paint, pen.toPaint = WHITE, paint, toPaint
        end
    end
    return pen
end

function addPolyline(out, points, pen)
    local n = #points
    local halfWidth = pen.halfWidth
    local firstNx, firstNy -- normal of the first segment, half the width long
    local lastNx, lastNy
    for i = 1, n - 3, 2 do
        local x0, y0 = points[i], points[i + 1]
        local x1, y1 = points[i + 2], points[i + 3]
        local dx, dy = x1 - x0, y1 - y0
        local length = math.sqrt(dx * dx + dy * dy)
        if length > 0 then
            local nx, ny = -dy / length * halfWidth, dx / length * halfWidth
            addSegment(out, x0, y0, x1, y1, nx, ny, pen)
            if lastNx then
                addBevel(out, x0, y0, lastNx, lastNy, nx, ny, pen)
            else
                firstNx, firstNy = nx, ny
            end
            lastNx, lastNy = nx, ny
        end
    end

    -- a closed line has one more joint, where it ends
    local isClosed = n >= 6 and points[1] == points[n - 1] and points[2] == points[n]
    if isClosed and lastNx then
        addBevel(out, points[1], points[2], lastNx, lastNy, firstNx, firstNy, pen)
    end
end

-- The two quads of a segment, one going `nx, ny` to a side of the line and one to the other. The
-- vertices on the line are apart: the shader softens the edge by how far from them a pixel is.
function addSegment(out, x0, y0, x1, y1, nx, ny, pen)
    local base = out.count
    addSide(out, x0, y0, 0, 0, pen)
    addSide(out, x1, y1, 0, 0, pen)
    addSide(out, x1, y1, nx, ny, pen)
    addSide(out, x0, y0, nx, ny, pen)
    addSide(out, x1, y1, -nx, -ny, pen)
    addSide(out, x0, y0, -nx, -ny, pen)
    addTriangles(out, base, 1, 2, 2, 3)
    addTriangles(out, base, 1, 4, 4, 5)
end

-- Fills the gap between two segments that meet at x, y with the normals `a` and `b`. Done on both
-- sides: on the inner one the segments cover it anyway.
function addBevel(out, x, y, ax, ay, bx, by, pen)
    local base = out.count
    addSide(out, x, y, 0, 0, pen)
    addSide(out, x, y, ax, ay, pen)
    addSide(out, x, y, bx, by, pen)
    addSide(out, x, y, -ax, -ay, pen)
    addSide(out, x, y, -bx, -by, pen)
    addTriangles(out, base, 1, 2, 3, 4)
end

-- A vertex of a line, `nx, ny` to the side of the point x, y of it. In one color, the shader opens
-- it (see Vertex). A paint needs to know where the pixel is, so the vertex is put there right away.
function addSide(out, x, y, nx, ny, pen)
    local toPaint = pen.toPaint
    if not toPaint then
        addVertex(out, x, y, nx, ny, 0, pen.color)
        return
    end
    x, y = x + nx, y + ny
    local u, v = placeInPaint(toPaint, x, y)
    addVertex(out, x, y, u, v, pen.paint, pen.color)
end

function addVertex(out, x, y, u, v, paint, color)
    local list = out.vertices
    local n = #list
    list[n + 1], list[n + 2] = x, y
    list[n + 3], list[n + 4] = u, v
    list[n + 5] = paint
    list[n + 6], list[n + 7], list[n + 8], list[n + 9] = color[1], color[2], color[3], color[4]
    out.count = out.count + 1
end

-- Two triangles that share the vertex `base`; a, b and c, d are the other two of each, from it.
function addTriangles(out, base, a, b, c, d)
    local indices = out.indices
    local n = #indices
    indices[n + 1], indices[n + 2], indices[n + 3] = base, base + a, base + b
    indices[n + 4], indices[n + 5], indices[n + 6] = base, base + c, base + d
end

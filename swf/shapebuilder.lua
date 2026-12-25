-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Collects the edges of an outline by style, and makes the shape of them at the end.
--
-- Every edge is kept with its fill on the right: as it goes for fill1, turned around for fill0. The
-- edges of one style then chain into closed rings, the outer ones wound one way and the holes the
-- other, which math/tessellator.lua turns into triangles.
ShapeBuilder = Object:extend()

-- Curves become as few segments as keep the chords this close to them, in pixels. Every vertex is
-- paid for on the GPU and on every copy of the shape.
local TOLERANCE = 0.2
local MAX_STEPS = 16

local addFillEdge, addLineEdge, makeFills, makeLines

-- `tolerance` is for outlines that are not in pixels.
function ShapeBuilder:new(tolerance)
    self.tolerance = tolerance or TOLERANCE
    self.fill0, self.fill1, self.line = 0, 0, 0 -- index of the style in use, 0 for none
    self.fillEdges = {} -- fill index -> { x0, y0, x1, y1, ... }
    self.polylines = {} -- line index -> { { x, y, x, y, ... }, ... }
    self.polyline = nil -- the one being extended
    self.layers = {} -- { fills, lines }: how many styles came before each layer after the first
end

-- What is drawn with the styles that come from here on goes over all that was drawn before, its
-- lines included: new styles in the middle of a shape.
function ShapeBuilder:newLayer(fillCount, lineCount)
    self.layers[#self.layers + 1] = { fills = fillCount, lines = lineCount }
end

-- An index that is nil leaves its style as it is.
function ShapeBuilder:setStyles(fill0, fill1, line)
    self.fill0 = fill0 or self.fill0
    self.fill1 = fill1 or self.fill1
    self.line = line or self.line
    self.polyline = nil
end

function ShapeBuilder:edge(x0, y0, x1, y1)
    local fill0, fill1 = self.fill0, self.fill1

    -- an edge with the same fill on both sides bounds nothing
    if fill0 ~= fill1 then
        if fill0 > 0 then
            addFillEdge(self.fillEdges, fill0, x1, y1, x0, y0)
        end
        if fill1 > 0 then
            addFillEdge(self.fillEdges, fill1, x0, y0, x1, y1)
        end
    end

    if self.line > 0 then
        addLineEdge(self, x0, y0, x1, y1)
    end
end

-- A quadratic curve (start, control, end), as edges. With n equal steps the chords are at most
-- |p0 - 2c + p1| / 4n² away from it, so the steps follow the bend of the curve and not its length.
function ShapeBuilder:curve(x0, y0, cx, cy, x1, y1)
    local bendX, bendY = x0 - 2 * cx + x1, y0 - 2 * cy + y1
    local bend = math.sqrt(bendX * bendX + bendY * bendY)
    local steps = math.ceil(math.sqrt(bend / (4 * self.tolerance)))
    steps = math.max(1, math.min(MAX_STEPS, steps))

    -- the points in between, and then the end as it is given, with no rounding
    local x, y = x0, y0
    for i = 1, steps - 1 do
        local t = i / steps
        local u = 1 - t
        local nextX = u * u * x0 + 2 * u * t * cx + t * t * x1
        local nextY = u * u * y0 + 2 * u * t * cy + t * t * y1
        self:edge(x, y, nextX, nextY)
        x, y = nextX, nextY
    end
    self:edge(x, y, x1, y1)
end

-- The shape, as Tessellator.shape takes it: { fills, lines }, with only the styles that have edges,
-- or { parts } when there is more than one layer: the { fills, lines } of each, in the order they
-- are drawn.
--   fills  the fields of the style (swf/shapestyles.lua) and edges { x0, y0, x1, y1, ... }
--   lines  { color, width, polys, fill }, with `fill` only for a line that is not in one color
function ShapeBuilder:finish(fillStyles, lineStyles)
    local parts = {}

    -- the styles of both kinds are numbered in the order of the layers
    local lastFill, lastLine = 0, 0 -- of the layer before
    for i = 1, #self.layers + 1 do
        -- a layer ends where the next one starts, and the last one with the styles
        local stop = self.layers[i] or { fills = #fillStyles, lines = #lineStyles }
        parts[i] = {
            fills = makeFills(self, fillStyles, lastFill + 1, stop.fills),
            lines = makeLines(self, lineStyles, lastLine + 1, stop.lines),
        }
        lastFill, lastLine = stop.fills, stop.lines
    end

    if #parts == 1 then
        return parts[1]
    end
    return { parts = parts }
end

function addFillEdge(fillEdges, fill, x0, y0, x1, y1)
    local edges = fillEdges[fill]
    if not edges then
        edges = {}
        fillEdges[fill] = edges
    end
    local n = #edges
    edges[n + 1], edges[n + 2], edges[n + 3], edges[n + 4] = x0, y0, x1, y1
end

function addLineEdge(builder, x0, y0, x1, y1)
    -- extend the current polyline when the edge starts where it ends
    local polyline = builder.polyline
    local n = polyline and #polyline
    if polyline and polyline[n - 1] == x0 and polyline[n] == y0 then
        polyline[n + 1], polyline[n + 2] = x1, y1
        return
    end

    -- start another one
    polyline = { x0, y0, x1, y1 }
    builder.polyline = polyline
    local polylines = builder.polylines[builder.line]
    if not polylines then
        polylines = {}
        builder.polylines[builder.line] = polylines
    end
    polylines[#polylines + 1] = polyline
end

-- The fills of the styles from `first` to `last` that have edges. Each is a new table: the style is
-- not this shape's to change.
function makeFills(builder, styles, first, last)
    local fills = {}
    for i = first, last do
        local style, edges = styles[i], builder.fillEdges[i]
        if edges then
            fills[#fills + 1] = {
                kind = style.kind,
                color = style.color,
                id = style.id,
                matrix = style.matrix,
                stops = style.stops,
                repeating = style.repeating,
                edges = edges,
            }
        end
    end
    return fills
end

function makeLines(builder, styles, first, last)
    local lines = {}
    for i = first, last do
        local style, polylines = styles[i], builder.polylines[i]
        if polylines then
            lines[#lines + 1] = {
                color = style.color,
                width = style.width,
                polys = polylines,
                fill = style.fill,
            }
        end
    end
    return lines
end

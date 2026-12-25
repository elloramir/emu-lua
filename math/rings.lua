-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- From the loose edges of a fill to polygons with holes, which is what Earcut takes.
-- A SWF fill is a bag of edges (x0, y0, x1, y1, ...), all with the painted side on their right, so
-- the outlines turn one way and the holes the other.
-- A ring is a closed outline as a flat list of points { x1, y1, x2, y2, ... }.
-- Reference: Ruffle does the same from edges to paths, in
-- https://github.com/ruffle-rs/ruffle/blob/master/render/src/shape_utils.rs
Rings = {}

-- When edges are followed, two points are the same one when they round to the same cell of a grid
-- with this many cells in a pixel. Two that are closer than a cell can still be in different ones.
local GRID = 64

local MIN_AREA = 1e-9 -- a ring with less than this has nothing inside
local TRIANGLE = 6 -- numbers in the smallest ring that paints something: three points

local SAMPLES = 3 -- how many points of a ring are asked to know if it is inside another

-- keyOf packs two grid coordinates in one double (53 bits): each is moved to be positive and
-- gets 26 bits.
local KEY_OFFSET = 2 ^ 24
local KEY_SHIFT = 2 ^ 26

local keyOf, edgesByStart, takeEdge, followRings, cutLoop
local measure, boxOf, isBigger, isAround, joinPoints, isPointInside

-- Follows the edges end to start into closed rings.
function Rings.chain(edges)
    local leaving = edgesByStart(edges)
    local isUsed = {}
    local rings = {}
    for edge = 1, #edges / 4 do
        if not isUsed[edge] then
            isUsed[edge] = true
            followRings(edges, edge, leaving, isUsed, rings)
        end
    end
    return rings
end

-- Joins each outline with the holes inside it: a list of { points, holes } as Earcut.triangulate
-- takes them. The even-odd rule tells outlines from holes, as in Flash; the way a ring turns does
-- not, as the outlines of a font do not always turn as they should. A ring inside an even number of
-- others is an outline, and one inside an odd number is a hole of the smallest around it.
function Rings.group(rings)
    local list = measure(rings)
    local outlines = {}

    -- from the biggest down: what can be around a ring is before it
    for i = 1, #list do
        local item = list[i]

        -- how many are around it, and the smallest of them
        local around, depth = nil, 0
        for k = i - 1, 1, -1 do
            if isAround(list[k], item) then
                around = around or list[k]
                depth = depth + 1
            end
        end

        if depth % 2 == 0 then
            item.holes = {}
            outlines[#outlines + 1] = item
        elseif around.holes then
            -- without `holes` the one around is a hole too, which only happens when rings cross and
            -- the votes of isAround disagree: this one is dropped
            around.holes[#around.holes + 1] = item.ring
        end
    end

    local groups = {}
    for i, outline in ipairs(outlines) do
        groups[i] = joinPoints(outline)
    end
    return groups
end

function keyOf(x, y)
    local column = math.floor(x * GRID + 0.5) + KEY_OFFSET
    local row = math.floor(y * GRID + 0.5) + KEY_OFFSET
    return column * KEY_SHIFT + row
end

-- Key of a point -> the edges that leave it, as a stack. Filled from the last edge to the first, so
-- the first one is on top.
function edgesByStart(edges)
    local leaving = {}
    for edge = #edges / 4, 1, -1 do
        local k = (edge - 1) * 4
        local key = keyOf(edges[k + 1], edges[k + 2])
        local stack = leaving[key]
        if not stack then
            stack = {}
            leaving[key] = stack
        end
        stack[#stack + 1] = edge
    end
    return leaving
end

-- Pops the next edge of `stack` that is in no ring yet, or nil.
function takeEdge(stack, isUsed)
    while stack and #stack > 0 do
        local edge = stack[#stack]
        stack[#stack] = nil
        if not isUsed[edge] then
            isUsed[edge] = true
            return edge
        end
    end
    return nil
end

-- Follows the chain that starts with `edge`, and adds its rings to `rings`: a chain that comes
-- again to a point it has been at made a loop, which is a ring of its own, as Earcut takes none
-- that touches itself.
function followRings(edges, edge, leaving, isUsed, rings)
    local k = (edge - 1) * 4
    local ring = { edges[k + 1], edges[k + 2] } -- the points still in no loop
    local keys = { keyOf(edges[k + 1], edges[k + 2]) } -- the key of each
    local placeOf = { [keys[1]] = 1 } -- key -> which point of the ring it is

    -- go from the end of each edge to one that starts there
    local x, y = edges[k + 3], edges[k + 4]
    while true do
        local key = keyOf(x, y)
        local place = placeOf[key]
        if place then
            local loop = cutLoop(ring, keys, placeOf, place)
            if #loop >= TRIANGLE then
                rings[#rings + 1] = loop
            end
        else
            keys[#keys + 1] = key
            placeOf[key] = #keys
            ring[#ring + 1] = x
            ring[#ring + 1] = y
        end

        local nextEdge = takeEdge(leaving[key], isUsed)
        if not nextEdge then
            break
        end
        k = (nextEdge - 1) * 4
        x, y = edges[k + 3], edges[k + 4]
    end

    -- an open outline (a broken file): closed where it stops
    if #ring >= TRIANGLE then
        rings[#rings + 1] = ring
    end
end

-- Takes out of `ring` its points from number `place` on, and answers them as a ring. The point at
-- `place` stays too, as the chain goes on from it.
function cutLoop(ring, keys, placeOf, place)
    local loop = {}
    for i = place, #keys do
        loop[#loop + 1], loop[#loop + 2] = ring[i * 2 - 1], ring[i * 2]
    end

    -- from the end, so the lists never have a gap
    for i = #keys, place + 1, -1 do
        placeOf[keys[i]] = nil
        keys[i], ring[i * 2], ring[i * 2 - 1] = nil, nil, nil
    end
    return loop
end

-- The rings that have an inside, each with its area and its box, the biggest first.
function measure(rings)
    local list = {}
    for _, ring in ipairs(rings) do
        local area = math.abs(Earcut.doubleArea(ring, 1, #ring)) / 2
        if area > MIN_AREA then
            local x0, y0, x1, y1 = boxOf(ring)
            list[#list + 1] = {
                ring = ring, area = area, order = #list, x0 = x0, y0 = y0, x1 = x1, y1 = y1,
            }
        end
    end
    table.sort(list, isBigger)
    return list
end

function boxOf(ring)
    local x0, y0, x1, y1 = ring[1], ring[2], ring[1], ring[2]
    for i = 3, #ring, 2 do
        local x, y = ring[i], ring[i + 1]
        x0, x1 = math.min(x0, x), math.max(x1, x)
        y0, y1 = math.min(y0, y), math.max(y1, y)
    end
    return x0, y0, x1, y1
end

-- Between equals the first one is first: table.sort does not keep their order.
function isBigger(a, b)
    if a.area ~= b.area then
        return a.area > b.area
    end
    return a.order < b.order
end

-- Whether ring `inner` is inside ring `outer`, that is not smaller. Rings often touch, and a
-- point on the line of the other can fall on either side. So three points are asked, spread around
-- the ring, and most of them decide. They are middles of edges, as corners are where rings touch.
function isAround(outer, inner)
    if inner.x0 < outer.x0 or inner.x1 > outer.x1 or inner.y0 < outer.y0 or inner.y1 > outer.y1 then
        return false
    end

    local ring = inner.ring
    local count = #ring / 2 -- points
    local votes = 0
    for sample = 0, SAMPLES - 1 do
        -- the edge from point i to point j, both from 0
        local i = math.floor(count * sample / SAMPLES)
        local j = (i + 1) % count
        local x = (ring[i * 2 + 1] + ring[j * 2 + 1]) / 2
        local y = (ring[i * 2 + 2] + ring[j * 2 + 2]) / 2
        if isPointInside(x, y, outer.ring) then
            votes = votes + 1
        end
    end
    return votes > SAMPLES / 2
end

-- The points of the outline and then of its holes, with the vertex where each hole starts.
function joinPoints(outline)
    local points, starts = {}, {}
    for i = 1, #outline.ring do
        points[i] = outline.ring[i]
    end
    for _, hole in ipairs(outline.holes) do
        starts[#starts + 1] = #points / 2 + 1
        for i = 1, #hole do
            points[#points + 1] = hole[i]
        end
    end
    return { points = points, holes = starts }
end

-- Even-odd rule: a ray from the point crosses the ring an odd number of times.
function isPointInside(px, py, ring)
    local isInside = false
    local n = #ring
    local jx, jy = ring[n - 1], ring[n]
    for i = 1, n, 2 do
        local ix, iy = ring[i], ring[i + 1]
        if (iy > py) ~= (jy > py) and px < (jx - ix) * (py - iy) / (jy - iy) + ix then
            isInside = not isInside
        end
        jx, jy = ix, iy
    end
    return isInside
end

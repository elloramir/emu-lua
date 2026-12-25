-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Cuts a polygon with holes in triangles, by ear clipping: an ear is a corner whose triangle has no
-- other vertex inside, so it can be cut off and the rest is still a polygon.
-- Port of version 2.2.4 of mapbox/earcut, without its z-order hash:
-- https://github.com/mapbox/earcut/blob/v2.2.4/src/earcut.js
-- The functions keep the names of the original, to read them side by side. Those that are not there
-- are pieces cut out of its longer ones (clipFurther, leftmostOfHole, findEdgeToTheLeft and
-- addTriangle) or have another name in it (Earcut.triangulate is earcut, Earcut.doubleArea is
-- signedArea, isMoreToTheLeft is compareX). Pure Lua, runs in the workers.
-- The algorithm is explained, with drawings, by David Eberly in
-- https://www.geometrictools.com/Documentation/TriangulationByEarClipping.pdf
--
-- The way to follow: each hole is linked to the outer ring (eliminateHoles), which leaves one
-- ring; its ears are cut one by one (earcutLinked); and when none is left before the end, because
-- the ring crosses or touches itself, it is mended and tried again (clipFurther).
--
-- A ring is a circular list of nodes { i, x, y, prev, next, steiner }, where `i` is the vertex and
-- `steiner` marks a hole of one point, which must not be taken for a useless one.
Earcut = {}

local abs  = math.abs
local max  = math.max
local min  = math.min
local huge = math.huge

-- What earcutLinked tries on a ring with no ears left, in this order.
local PASS_CLIP  = 0 -- drop the useless points
local PASS_CURE  = 1 -- cut off small self intersections
local PASS_SPLIT = 2 -- split the ring in two

local linkedList, filterPoints, earcutLinked, clipFurther, isEar
local cureLocalIntersections, splitEarcut
local eliminateHoles, leftmostOfHole, isMoreToTheLeft, eliminateHole
local findHoleBridge, findEdgeToTheLeft
local sectorContainsSector, getLeftmost
local pointInTriangle, isValidDiagonal, area, equals, intersects, onSegment, sign
local intersectsPolygon, locallyInside, middleInside
local splitPolygon, insertNode, removeNode, addTriangle

-- `points` is flat { x1, y1, x2, y2, ... }: the outer ring, then every hole. `holes` has the vertex
-- (from 1) where each hole starts, and can be nil. Returns the triangles, three vertices (from 1)
-- each, in one flat list.
function Earcut.triangulate(points, holes)
    local out = {}
    local hasHoles = holes and #holes > 0
    local outerLength = #points
    if hasHoles then
        outerLength = (holes[1] - 1) * 2
    end

    local outer = linkedList(points, 1, outerLength, true)
    if not outer or outer.next == outer.prev then
        return out
    end
    if hasHoles then
        outer = eliminateHoles(points, holes, outer)
    end
    earcutLinked(outer, out, PASS_CLIP)
    return out
end

-- Twice the area of the ring in `points` from `first` to `last` (places in the flat list: the x of
-- its first point and the y of its last one). The sign says which way it turns.
function Earcut.doubleArea(points, first, last)
    local sum = 0
    local j = last - 1
    for i = first, last, 2 do
        sum = sum + (points[j] - points[i]) * (points[i + 1] + points[j + 1])
        j = i
    end
    return sum
end

-- The ring in `points` from `first` to `last` (as in Earcut.doubleArea), turning the way asked.
function linkedList(points, first, last, clockwise)
    local node
    local isClockwise = Earcut.doubleArea(points, first, last) > 0
    if clockwise == isClockwise then
        for i = first, last, 2 do
            node = insertNode((i + 1) / 2, points[i], points[i + 1], node)
        end
    else
        for i = last - 1, first, -2 do
            node = insertNode((i + 1) / 2, points[i], points[i + 1], node)
        end
    end

    -- the last point can repeat the first
    if node and equals(node, node.next) then
        removeNode(node)
        node = node.next
    end
    return node
end

-- Drops the repeated and collinear points between `start` and `stop` (the whole ring by default).
function filterPoints(start, stop)
    if not start then
        return start
    end
    stop = stop or start

    -- dropping a point can make the one before it useless: go back to it and stop there
    local p = start
    repeat
        local again = false
        local isUseless = equals(p, p.next) or area(p.prev, p, p.next) == 0
        if isUseless and not p.steiner then
            removeNode(p)
            p = p.prev
            stop = p
            if p == p.next then
                break
            end
            again = true
        else
            p = p.next
        end
    until not again and p == stop
    return stop
end

-- Goes around the ring cutting ears off until two points are left.
function earcutLinked(ear, out, pass)
    if not ear then
        return
    end
    local stop = ear
    while ear.prev ~= ear.next do
        local prev, nxt = ear.prev, ear.next
        if isEar(ear) then
            addTriangle(out, prev, ear, nxt)
            removeNode(ear)

            -- skipping the next vertex gives fewer thin triangles
            ear = nxt.next
            stop = nxt.next
        else
            ear = nxt
            if ear == stop then
                clipFurther(ear, out, pass)
                break
            end
        end
    end
end

-- A whole turn without an ear: `pass` says what was already tried on the ring.
function clipFurther(ear, out, pass)
    if pass == PASS_CLIP then
        earcutLinked(filterPoints(ear), out, PASS_CURE)
    elseif pass == PASS_CURE then
        local cured = cureLocalIntersections(filterPoints(ear), out)
        earcutLinked(cured, out, PASS_SPLIT)
    else
        splitEarcut(ear, out)
    end
end

function isEar(ear)
    local a, b, c = ear.prev, ear, ear.next
    if area(a, b, c) >= 0 then
        return false -- the corner points inwards
    end

    -- the box around the triangle rejects most points without testing the triangle
    local ax, ay, bx, by, cx, cy = a.x, a.y, b.x, b.y, c.x, c.y
    local x0, y0 = min(ax, bx, cx), min(ay, by, cy)
    local x1, y1 = max(ax, bx, cx), max(ay, by, cy)
    local p = c.next
    while p ~= a do
        local px, py = p.x, p.y
        local isInBox = px >= x0 and px <= x1 and py >= y0 and py <= y1
        if isInBox and pointInTriangle(ax, ay, bx, by, cx, cy, px, py)
            and area(p.prev, p, p.next) >= 0 then
            return false
        end
        p = p.next
    end
    return true
end

-- Where the edge before `p` crosses the one after the next point, cuts the crossing off.
function cureLocalIntersections(start, out)
    local p = start
    repeat
        local a, b = p.prev, p.next.next
        if not equals(a, b) and intersects(a, p, p.next, b)
            and locallyInside(a, b) and locallyInside(b, a) then
            addTriangle(out, a, p, b)
            removeNode(p)
            removeNode(p.next)
            p = b
            start = b
        end
        p = p.next
    until p == start
    return filterPoints(p)
end

-- Splits the ring by the first diagonal that fits, and starts again with each half.
function splitEarcut(start, out)
    -- try each vertex with all but its neighbors
    local a = start
    repeat
        local b = a.next.next
        while b ~= a.prev do
            if a.i ~= b.i and isValidDiagonal(a, b) then
                -- each half is a new ring: nothing was tried on it yet
                local c = splitPolygon(a, b)
                a = filterPoints(a, a.next)
                c = filterPoints(c, c.next)
                earcutLinked(a, out, PASS_CLIP)
                earcutLinked(c, out, PASS_CLIP)
                return
            end
            b = b.next
        end
        a = a.next
    until a == start
end

-- Links every hole to the outer ring with a bridge, which leaves one ring without holes.
function eliminateHoles(points, holes, outer)
    local queue = {}
    for h = 1, #holes do
        queue[#queue + 1] = leftmostOfHole(points, holes, h) -- nil adds nothing
    end

    -- from left to right, so a bridge can go through the holes already linked
    table.sort(queue, isMoreToTheLeft)
    for i = 1, #queue do
        outer = eliminateHole(queue[i], outer)
    end
    return outer
end

-- Makes the ring of hole `h` and answers its leftmost point, or nil when it has none.
function leftmostOfHole(points, holes, h)
    -- it goes from its start to that of the next one
    local first = (holes[h] - 1) * 2 + 1
    local last = #points
    if h < #holes then
        last = (holes[h + 1] - 1) * 2
    end

    local list = linkedList(points, first, last, false)
    if not list then
        return nil
    end
    if list == list.next then
        list.steiner = true
    end
    return getLeftmost(list)
end

function isMoreToTheLeft(a, b)
    return a.x < b.x
end

-- Links a hole to the outer ring, and answers the ring they make.
function eliminateHole(hole, outer)
    local bridge = findHoleBridge(hole, outer)
    if not bridge then
        return outer
    end
    local reverse = splitPolygon(bridge, hole)
    filterPoints(reverse, reverse.next)
    return filterPoints(bridge, bridge.next)
end

-- The vertex of the outer ring that the leftmost point of a hole can be linked to without crossing
-- an edge, or nil. This is section 4 of the article of Eberly, "Finding Mutually Visible
-- Vertices", with the ray to the left instead of to the right.
function findHoleBridge(hole, outer)
    local hx, hy = hole.x, hole.y
    local m, qx = findEdgeToTheLeft(hole, outer)
    if not m or qx == hx then
        return m -- nothing on the left, or the hole touches the edge
    end

    -- the triangle between the hole, where the ray hits the edge (qx, hy) and `m`, in the order
    -- pointInTriangle takes it
    local mx, my = m.x, m.y
    local firstX, lastX = qx, hx
    if hy < my then
        firstX, lastX = hx, qx
    end

    -- a vertex inside it would be in the way: the bridge goes to the one with the smallest angle
    -- from the ray (between equals, the nearest)
    local stop = m
    local tanMin = huge
    local p = m
    repeat
        if hx >= p.x and p.x >= mx and hx ~= p.x
            and pointInTriangle(firstX, hy, mx, my, lastX, hy, p.x, p.y) then
            local tan = abs(hy - p.y) / (hx - p.x)
            local isNearer = p.x > m.x or (p.x == m.x and sectorContainsSector(m, p))
            local isBetter = tan < tanMin or (tan == tanMin and isNearer)
            if isBetter and locallyInside(p, hole) then
                m = p
                tanMin = tan
            end
        end
        p = p.next
    until p == stop
    return m
end

-- Throws a ray from the hole to the left. The edge it hits first: the end of it with the smaller x,
-- and the x where it was hit. nil when it hits nothing.
function findEdgeToTheLeft(hole, outer)
    local hx, hy = hole.x, hole.y

    -- of the edges that go up through the height of the hole, the one hit nearest to it
    local hitX = -huge
    local found
    local p = outer
    repeat
        local n = p.next
        if hy <= p.y and hy >= n.y and n.y ~= p.y then
            local x = p.x + (hy - p.y) * (n.x - p.x) / (n.y - p.y)
            if x <= hx and x > hitX then
                hitX = x
                found = p.x < n.x and p or n
                if x == hx then
                    break -- the hole touches this edge: nothing is nearer
                end
            end
        end
        p = n
    until p == outer
    return found, hitX
end

-- Whether the corner at `m` contains the one at `p`, when both are at the same place.
function sectorContainsSector(m, p)
    return area(m.prev, m, p.prev) < 0 and area(p.next, m, m.next) < 0
end

function getLeftmost(start)
    local p, leftmost = start, start
    repeat
        if p.x < leftmost.x or (p.x == leftmost.x and p.y < leftmost.y) then
            leftmost = p
        end
        p = p.next
    until p == start
    return leftmost
end

-- Whether p is in the triangle a, b, c or on its sides: it is on the same side of the three.
function pointInTriangle(ax, ay, bx, by, cx, cy, px, py)
    return (cx - px) * (ay - py) >= (ax - px) * (cy - py)
       and (ax - px) * (by - py) >= (bx - px) * (ay - py)
       and (bx - px) * (cy - py) >= (cx - px) * (by - py)
end

-- Whether the line from `a` to `b` is inside the ring and crosses none of its edges.
function isValidDiagonal(a, b)
    if a.next.i == b.i or a.prev.i == b.i or intersectsPolygon(a, b) then
        return false
    end
    if locallyInside(a, b) and locallyInside(b, a) and middleInside(a, b)
        and (area(a.prev, a, b.prev) ~= 0 or area(a, b.prev, b) ~= 0) then
        return true
    end
    -- two vertices at the same place: splits where the ring touches itself
    return equals(a, b) and area(a.prev, a, a.next) > 0 and area(b.prev, b, b.next) > 0
end

-- Twice the area of a triangle; negative when the corner at `q` is convex.
function area(p, q, r)
    return (q.y - p.y) * (r.x - q.x) - (q.x - p.x) * (r.y - q.y)
end

function equals(a, b)
    return a.x == b.x and a.y == b.y
end

-- Whether the segments p1-q1 and p2-q2 cross or touch.
function intersects(p1, q1, p2, q2)
    local o1, o2 = sign(area(p1, q1, p2)), sign(area(p1, q1, q2))
    local o3, o4 = sign(area(p2, q2, p1)), sign(area(p2, q2, q1))
    if o1 ~= o2 and o3 ~= o4 then
        return true
    end

    -- an end of one on the line of the other
    return (o1 == 0 and onSegment(p1, p2, q1))
        or (o2 == 0 and onSegment(p1, q2, q1))
        or (o3 == 0 and onSegment(p2, p1, q2))
        or (o4 == 0 and onSegment(p2, q1, q2))
end

-- Whether `q`, on the line through `p` and `r`, is between them.
function onSegment(p, q, r)
    return q.x <= max(p.x, r.x) and q.x >= min(p.x, r.x)
       and q.y <= max(p.y, r.y) and q.y >= min(p.y, r.y)
end

function sign(value)
    if value > 0 then
        return 1
    end
    if value < 0 then
        return -1
    end
    return 0
end

-- Whether the line from `a` to `b` crosses an edge of the ring other than those that end in them.
function intersectsPolygon(a, b)
    local p = a
    repeat
        local n = p.next
        local isNeighbor = p.i == a.i or n.i == a.i or p.i == b.i or n.i == b.i
        if not isNeighbor and intersects(p, n, a, b) then
            return true
        end
        p = n
    until p == a
    return false
end

-- Whether the line from `a` to `b` leaves `a` towards the inside of the ring.
function locallyInside(a, b)
    if area(a.prev, a, a.next) < 0 then
        return area(a, b, a.next) >= 0 and area(a, a.prev, b) >= 0
    end
    return area(a, b, a.prev) < 0 or area(a, a.next, b) < 0
end

-- Whether the middle of the line from `a` to `b` is inside the ring (even-odd rule).
function middleInside(a, b)
    local p = a
    local inside = false
    local px, py = (a.x + b.x) / 2, (a.y + b.y) / 2
    repeat
        local n = p.next
        if (p.y > py) ~= (n.y > py) and n.y ~= p.y
            and px < (n.x - p.x) * (py - p.y) / (n.y - p.y) + p.x then
            inside = not inside
        end
        p = n
    until p == a
    return inside
end

-- Links `a` to `b`: a ring becomes two, and two rings (a hole and its outline) become one. The link
-- has two sides, so both points are copied. Returns the copy of `b`.
function splitPolygon(a, b)
    local a2 = { i = a.i, x = a.x, y = a.y }
    local b2 = { i = b.i, x = b.x, y = b.y }
    local an, bp = a.next, b.prev
    a.next, b.prev = b, a
    a2.next, an.prev = an, a2
    b2.next, a2.prev = a2, b2
    bp.next, b2.prev = b2, bp
    return b2
end

-- Adds a vertex after `last`, or starts a ring with it.
function insertNode(i, x, y, last)
    local p = { i = i, x = x, y = y }
    if not last then
        p.prev, p.next = p, p
    else
        p.next, p.prev = last.next, last
        last.next.prev = p
        last.next = p
    end
    return p
end

function removeNode(p)
    p.next.prev = p.prev
    p.prev.next = p.next
end

function addTriangle(out, a, b, c)
    local n = #out
    out[n + 1], out[n + 2], out[n + 3] = a.i, b.i, c.i
end

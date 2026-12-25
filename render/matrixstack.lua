-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The matrices of the walk of BatchCompiler: at each level, the way from the node drawn there to
-- the root of the batch. There are two of them, a, b, c, d, tx, ty each: in the tick before, and
-- now. The shader draws the shape on its way from one to the other.
--
-- There is one stack, of the one compile that runs at a time. It is a C array kept between
-- compiles, so that a walk over thousands of nodes makes no garbage.
MatrixStack = {}

MatrixStack.DOUBLES = 12 -- of a level: the six numbers before, then the six of now

local DOUBLES = MatrixStack.DOUBLES
local BYTES = DOUBLES * ffi.sizeof("double")

-- A bigger change than these in one tick is a cut of the animation, not a move.
local MAX_TURN  = math.pi / 3
local MAX_MOVE  = 400 -- pixels
local MAX_SCALE = 2 -- times

local sqrt = math.sqrt
local atan2 = math.atan2
local abs = math.abs
local shortTurn = Affine.shortTurn

local capacity = 64 -- levels

-- Level n starts at n * DOUBLES. It is another array after a deeper level is reached: read it from
-- here each time.
MatrixStack.values = ffi.new("double[?]", capacity * DOUBLES)

local startOfMove, hasJumped, hasResized, hasTurned, reserve

function MatrixStack.setIdentity(level)
    reserve(level)
    local m, q = MatrixStack.values, level * DOUBLES
    ffi.fill(m + q, BYTES)
    m[q], m[q + 3] = 1, 1 -- a and d, before
    m[q + 6], m[q + 9] = 1, 1 -- and now
end

-- Writes in level + 1 the matrices of `child`, a child of the node of `level`: those of the level
-- times its own.
function MatrixStack.setChild(level, child)
    reserve(level + 1)
    local m = MatrixStack.values
    local p = level * DOUBLES
    local q = p + DOUBLES
    local now = child.matrix
    local before = startOfMove(child.before, now)

    -- of the tick before
    local a, b, c, d = m[p], m[p + 1], m[p + 2], m[p + 3]
    m[q]     = a * before.a + c * before.b
    m[q + 1] = b * before.a + d * before.b
    m[q + 2] = a * before.c + c * before.d
    m[q + 3] = b * before.c + d * before.d
    m[q + 4] = a * before.tx + c * before.ty + m[p + 4]
    m[q + 5] = b * before.tx + d * before.ty + m[p + 5]

    -- of now
    a, b, c, d = m[p + 6], m[p + 7], m[p + 8], m[p + 9]
    m[q + 6]  = a * now.a + c * now.b
    m[q + 7]  = b * now.a + d * now.b
    m[q + 8]  = a * now.c + c * now.d
    m[q + 9]  = b * now.c + d * now.d
    m[q + 10] = a * now.tx + c * now.ty + m[p + 10]
    m[q + 11] = b * now.tx + d * now.ty + m[p + 11]
end

-- Writes in the C array `out` the matrices of `level` times those in the array `inner`, from `q`
-- on.
function MatrixStack.multiply(level, inner, q, out)
    local m, p = MatrixStack.values, level * DOUBLES
    for i = 0, 6, 6 do -- of the tick before, and of now
        local a, b, c, d = m[p + i], m[p + i + 1], m[p + i + 2], m[p + i + 3]
        local o = q + i
        out[i]     = a * inner[o] + c * inner[o + 1]
        out[i + 1] = b * inner[o] + d * inner[o + 1]
        out[i + 2] = a * inner[o + 2] + c * inner[o + 3]
        out[i + 3] = b * inner[o + 2] + d * inner[o + 3]
        out[i + 4] = a * inner[o + 4] + c * inner[o + 5] + m[p + i + 4]
        out[i + 5] = b * inner[o + 4] + d * inner[o + 5] + m[p + i + 5]
    end
end

-- Writes in `level` the matrices of a node that is anywhere in the tree of `root`: a mask is not
-- always near what it masks. It stands still between the ticks.
function MatrixStack.setNode(level, node, root)
    reserve(level)
    local m, q = MatrixStack.values, level * DOUBLES
    local a, b, c, d, tx, ty = node:affineTo(root)
    m[q], m[q + 1], m[q + 2], m[q + 3], m[q + 4], m[q + 5] = a, b, c, d, tx, ty
    m[q + 6], m[q + 7], m[q + 8], m[q + 9], m[q + 10], m[q + 11] = a, b, c, d, tx, ty
end

-- Moves what is in `level` by x, y of its own coordinates: its scale and turn apply to them.
function MatrixStack.moveInside(level, x, y)
    local m, q = MatrixStack.values, level * DOUBLES
    m[q + 4] = m[q + 4] + m[q] * x + m[q + 2] * y
    m[q + 5] = m[q + 5] + m[q + 1] * x + m[q + 3] * y
    m[q + 10] = m[q + 10] + m[q + 6] * x + m[q + 8] * y
    m[q + 11] = m[q + 11] + m[q + 7] * x + m[q + 9] * y
end

-- Moves it by x, y of the coordinates of the batch.
function MatrixStack.move(level, x, y)
    local m, q = MatrixStack.values, level * DOUBLES
    m[q + 4], m[q + 5] = m[q + 4] + x, m[q + 5] + y
    m[q + 10], m[q + 11] = m[q + 10] + x, m[q + 11] + y
end

-- Writes the matrices of `level` in the list `place`, from 1.
function MatrixStack.copyTo(level, place)
    local m, q = MatrixStack.values, level * DOUBLES
    for i = 1, DOUBLES do
        place[i] = m[q + i - 1]
    end
end

-- Widens `box` { x0, y0, x1, y1 }, in the batch, to hold the bounds x0, y0, x1, y1 of what is in
-- `level`, both where it was and where it is.
function MatrixStack.widen(box, level, x0, y0, x1, y1)
    local m, q = MatrixStack.values, level * DOUBLES
    for p = q, q + 6, 6 do
        box[1], box[2], box[3], box[4] = Bounds.union(box[1], box[2], box[3], box[4],
            Bounds.transform(x0, y0, x1, y1,
                m[p], m[p + 1], m[p + 2], m[p + 3], m[p + 4], m[p + 5]))
    end
end

-- The matrix a child is drawn moving from, on its way to `now`: `before`, or `now` itself (it is
-- already there) when the change is a cut of the animation. Without this a piece that is replaced
-- or flipped would be seen spinning into place. Both are { a, b, c, d, tx, ty } tables of the
-- timeline.
function startOfMove(before, now)
    if not before or before == now then
        return now
    end
    if hasJumped(before, now) then
        return now
    end

    -- most children only move
    if before.a == now.a and before.b == now.b and before.c == now.c and before.d == now.d then
        return before
    end

    -- the determinant changes sign when it is mirrored
    local detBefore = before.a * before.d - before.b * before.c
    local detNow = now.a * now.d - now.b * now.c
    if detBefore * detNow <= 0 or hasResized(before, now) or hasTurned(before, now) then
        return now
    end
    return before
end

function hasJumped(before, now)
    return abs(now.tx - before.tx) > MAX_MOVE or abs(now.ty - before.ty) > MAX_MOVE
end

-- The length of each axis is its scale.
function hasResized(before, now)
    local sx0 = sqrt(before.a * before.a + before.b * before.b)
    local sx1 = sqrt(now.a * now.a + now.b * now.b)
    local sy0 = sqrt(before.c * before.c + before.d * before.d)
    local sy1 = sqrt(now.c * now.c + now.d * now.d)
    return sx1 > MAX_SCALE * sx0 or sx0 > MAX_SCALE * sx1
        or sy1 > MAX_SCALE * sy0 or sy0 > MAX_SCALE * sy1
end

function hasTurned(before, now)
    local turnX = atan2(now.b, now.a) - atan2(before.b, before.a)
    local turnY = atan2(now.c, now.d) - atan2(before.c, before.d)
    return abs(shortTurn(turnX)) > MAX_TURN or abs(shortTurn(turnY)) > MAX_TURN
end

function reserve(level)
    if level < capacity then
        return
    end
    local grown = ffi.new("double[?]", capacity * 2 * DOUBLES)
    ffi.copy(grown, MatrixStack.values, capacity * BYTES)
    MatrixStack.values = grown
    capacity = capacity * 2
end

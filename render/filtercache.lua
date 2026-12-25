-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The pictures of the objects with soft filters: what is in the node is drawn on a canvas, the
-- filters run on it, and the screen gets one quad. A picture is made again only when the object
-- changes, grows or turns, or its colors change: moving it costs nothing.
--
-- They are all made before the frame is drawn (FilterCache.prepare), the inner ones first, as a
-- change of canvas in the middle of the frame would lose what is being drawn.
FilterCache = {}

local MAX_SIZE = 2048     -- pixels of a canvas: a bigger object is drawn smaller and grown
local SAME_SCALE = 0.001  -- the transforms come from positions, that are rounded
local SAME_PHASE = 0.06   -- pixels: how far a picture may be from where its object is
local KEPT_FRAMES = 120   -- a picture not shown for this long is thrown away
local COLOR_SIZE = 20     -- numbers of a color matrix that say what it does

-- node -> its picture. Fields of one:
--   canvas          the picture, nil when none was made yet
--   left, top       where it goes, in pixels from the origin of the node
--   shrink          pixels of the canvas to one of the screen
--   fx, fy          the part of a pixel the origin was at when it was drawn
--   isEmpty         the node has nothing in it
--   seen            the last frame it was asked for
--   tx, ty          where the origin was in that frame
--   lateSince       the tick it should have been made again in, nil when it was
-- and what it was drawn from: revision, version (of the Batch), filters, scale, the matrix a, b, c,
-- d and the color matrix `color`, an empty list for none.
local entries = setmetatable({}, { __mode = "k" })
local frame = 0

local isMade, isSame, isInPlace, keepColor, render, drawContent, currentTransform

-- Whether any filter of the node needs a picture of it.
function FilterCache.wants(node)
    local filters = node.filters
    if filters and Settings.softFilters then
        for i = 1, #filters do
            if filters[i].soft then
                return true
            end
        end
    end
    return false
end

-- Once a frame, before any picture is asked for.
function FilterCache.newFrame()
    frame = frame + 1
    if frame % KEPT_FRAMES ~= 0 then
        return
    end
    for node, entry in pairs(entries) do
        if frame - entry.seen > KEPT_FRAMES then
            if entry.canvas then
                entry.canvas:release()
            end
            entries[node] = nil
        end
    end
    FilterPass.trim()
end

-- Makes the picture of `node` if the one it has does not serve, with the transform of the node as
-- the current one of love.graphics. `color` is the color matrix of all that is in it, and `scale`
-- how many pixels one of the stage is.
function FilterCache.prepare(renderer, node, color, scale)
    local entry = entries[node]
    if not node:bounds() then
        if entry then
            entry.isEmpty = true
        end
        return
    end
    if not entry then
        entry = { color = {} }
        entries[node] = entry
    end
    entry.seen = frame
    entry.isEmpty = false

    -- the one of the tick before is shown for a little longer when there is no time for another
    local budget = renderer.budget
    if entry.canvas and not isMade(entry, node, renderer) then
        entry.lateSince = budget:postpone(entry.lateSince)
        if entry.lateSince then
            return
        end
    end

    -- the pictures inside it come first, and none of them can be late: this one would keep it
    budget:beginWhole()
    local batch = renderer:batchFor(node)
    renderer:prepareBatch(batch, color, scale)
    budget:endWhole()

    -- what stands still has its picture made for the part of a pixel it is at; what moves keeps
    -- the one it has, or it would be made again every frame
    local a, b, c, d, tx, ty = currentTransform()
    local isStill = entry.tx == tx and entry.ty == ty
    entry.tx, entry.ty = tx, ty
    local fx, fy = tx - math.floor(tx), ty - math.floor(ty)
    if entry.canvas and isSame(entry, node, batch, color, scale, a, b, c, d)
        and (not isStill or isInPlace(entry, fx, fy)) then
        return
    end

    entry.fx, entry.fy = fx, fy
    entry.revision, entry.version = node.revision, batch.version
    entry.filters, entry.scale = node.filters, scale
    entry.a, entry.b, entry.c, entry.d = a, b, c, d
    keepColor(entry, color)
    budget:beginWork()
    render(renderer, entry, node, batch, color)
    budget:endWork()
end

-- The picture made by `prepare`, and where it goes with the transform of the node as the current
-- one: canvas, x, y and scale, in pixels of what is drawn to. Nil when there is nothing to see.
function FilterCache.pictureOf(node)
    local entry = entries[node]
    if not entry or entry.isEmpty or not entry.canvas then
        return nil
    end

    -- on whole pixels, as it was drawn
    local tx, ty = love.graphics.transformPoint(0, 0)
    local x = math.floor(tx - entry.fx + 0.5) + entry.left
    local y = math.floor(ty - entry.fy + 0.5) + entry.top
    return entry.canvas, x, y, 1 / entry.shrink
end

-- Whether it was made after the last change of the node.
function isMade(entry, node, renderer)
    local batch = renderer.batches[node]
    return entry.revision == node.revision and batch and entry.version == batch.version
        and batch:isUpToDate(node, renderer.geometry)
end

-- Whether the picture shows what it would if made again, wherever it is.
function isSame(entry, node, batch, color, scale, a, b, c, d)
    if entry.revision ~= node.revision or entry.version ~= batch.version
        or entry.filters ~= node.filters or entry.scale ~= scale
        or math.abs(entry.a - a) > SAME_SCALE or math.abs(entry.b - b) > SAME_SCALE
        or math.abs(entry.c - c) > SAME_SCALE or math.abs(entry.d - d) > SAME_SCALE then
        return false
    end

    local kept = entry.color
    if not color then
        return kept[1] == nil
    end
    for i = 1, COLOR_SIZE do
        if kept[i] ~= color[i] then
            return false
        end
    end
    return true
end

-- Whether it was drawn at the part of a pixel its object is at now.
function isInPlace(entry, fx, fy)
    return math.abs(entry.fx - fx) < SAME_PHASE and math.abs(entry.fy - fy) < SAME_PHASE
end

function keepColor(entry, color)
    for i = 1, COLOR_SIZE do
        entry.color[i] = color and color[i] or nil
    end
end

function render(renderer, entry, node, batch, color)
    -- the whole pixels its content and what the filters paint around it take, from its origin
    local x0, y0, x1, y1 = node:bounds()
    x0, y0, x1, y1 = Bounds.transform(x0, y0, x1, y1, entry.a, entry.b, entry.c, entry.d, 0, 0)
    local padX, padY = FilterPass.reach(entry.filters, entry.scale)
    local left = math.floor(x0 + entry.fx) - padX
    local top = math.floor(y0 + entry.fy) - padY
    local width = math.ceil(x1 + entry.fx) + padX - left
    local height = math.ceil(y1 + entry.fy) + padY - top

    local shrink = math.min(1, MAX_SIZE / math.max(width, height))
    local content = FilterPass.take(
        FilterPass.rounded(math.max(1, width * shrink)),
        FilterPass.rounded(math.max(1, height * shrink)), Backdrop.samples())
    entry.left, entry.top, entry.shrink = left, top, shrink
    drawContent(renderer, entry, batch, color, content)

    -- the previous picture is used again by the next that has its size
    if entry.canvas then
        FilterPass.give(entry.canvas)
    end
    entry.canvas = FilterPass.apply(content, entry.filters, entry.scale * shrink)
end

-- Draws what is in the node on `canvas`, without the filters.
function drawContent(renderer, entry, batch, color, canvas)
    love.graphics.push("all")
    love.graphics.reset()
    love.graphics.setCanvas({ canvas, stencil = true })
    love.graphics.clear(0, 0, 0, 0)

    love.graphics.scale(entry.shrink)
    love.graphics.translate(entry.fx - entry.left, entry.fy - entry.top)
    local transform = love.math.newTransform()
    transform:setMatrix(
        entry.a, entry.c, 0, 0,
        entry.b, entry.d, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1)
    love.graphics.applyTransform(transform)
    renderer:drawPrepared(batch, color)

    -- the samples are resolved when the canvas is left, and the pop would set the scissor of the
    -- stage before that, which would cut what is resolved
    love.graphics.setCanvas()
    love.graphics.pop()
end

-- The current transform of love.graphics, as six numbers.
function currentTransform()
    local ox, oy = love.graphics.transformPoint(0, 0)
    local ax, ay = love.graphics.transformPoint(1, 0)
    local bx, by = love.graphics.transformPoint(0, 1)
    return ax - ox, ay - oy, bx - ox, by - oy, ox, oy
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Draws a branch of the display list, usually the whole stage. Keeps what the GPU needs for it: the
-- shaders, the paints, the geometry of the shapes, and a Batch for each node that is drawn by
-- itself: the stage, and the branches BatchCompiler takes apart because they keep changing.
--
-- A draw goes over the batches twice. First they are compiled and the pictures of the objects with
-- filters are made (prepareBatch), as that sets other canvases; then their commands are run.
--
-- The first is only done when something changed: between two ticks the shader moves what moves. And
-- what a tick changed does not have to be ready in the first frame after it: when the time for it
-- is over (WorkBudget), the rest is drawn where the tick before left it, and waits for the next.
-- References: https://love2d.org/wiki/Mesh and https://love2d.org/wiki/love.graphics.stencil
Renderer = Object:extend()

local HALF_STROKE = 0.5 -- pixels: a stroke is one wide at the least, as in Flash
local COPY_MARGIN = 4 -- pixels around a shape that its antialiasing and its strokes can reach
-- Pixels out of the canvas where a node still counts as on it: a stroke can be a little out of the
-- bounds, and what moves is ahead of them.
local OUTSIDE_MARGIN = 64

local NO_COLOR = {
    1, 0, 0, 0, 0,
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, 1, 0,
    1,
}

local shared

-- What the last command left set, so the next one only sets what changes:
--   shader          the one that draws, false for the plain one of love.graphics
--   state, mode     of the pass of a blend (render/blend.lua)
--   level           masks the stencil test asks for, 0 for no test
--   atlas, paints   textures the shader reads
--   t               how far it is from the last tick to this one
--   color           color matrix of the batch: false for none, nil when it was never sent
local bound = { state = "alpha", mode = Blend.OVER, level = 0 }

-- Used again by each batch, to make no garbage.
local transform = love.math.newTransform()
local columns, offsets = { {}, {}, {}, {} }, {}

local maskDrawable -- what drawMask draws: love.graphics.stencil gives its callback nothing

-- the size, in pixels, of the canvas or window being drawn to
local targetWidth, targetHeight = 0, 0

local measureTarget, isPrepared, listShapes, prepareNested, prepareInner
local begin, useShader, useState, bindBatch, sendColor, runCommands
local drawNested, drawFiltered, drawComposite, drawPicture, applyPlace, isOutside, screenBox
local drawShapes, copyUnder, setLevel, setMask, drawMask

-- The one renderer of the program, made the first time it is asked for.
function Renderer.shared()
    shared = shared or Renderer()
    return shared
end

function Renderer:new()
    self.atlas = PaintAtlas()
    self.geometry = GeometryCache(self.atlas)
    self.shader = Shader.new()
    self.pictureShader = Shader.newPicture()
    self.compositeShader = Shader.newComposite()
    self.shader:send("minHalfStroke", HALF_STROKE)

    self.t = 1 -- of the draw that is running, see Renderer:draw
    self.budget = WorkBudget()
    self.prepared = {} -- what the last prepareBatch of a whole stage was for: see isPrepared
    self.stageScale = 1 -- pixels to one of the stage: the sizes of the filters grow with it
    -- node -> its batch.
    -- FIXME: the keys are weak, and still a node drawn once is never collected: its batch points
    -- back at it (`head` of a block and `node` of a command, or their `parent`), and in LuaJIT a
    -- value that reaches its own weak key keeps both alive. Nothing takes them out by hand.
    self.batches = setmetatable({}, { __mode = "k" })
end

-- Draws what is in `node` with the current transform of love.graphics, without the node's own. `t`
-- is how far it is from the last tick to this one (0 to 1).
function Renderer:draw(node, t)
    self.t = t or 1
    measureTarget()
    local isOnScene = not love.graphics.getCanvas()
    local hasNews = not isPrepared(self, node)
    if not Settings.smoothMotion then
        self.t = 1
        -- nothing moves until the next tick
        if not hasNews and isOnScene and Backdrop.hasScene() then
            Backdrop.showScene()
            return
        end
    end
    if hasNews then
        self.budget:start()
        FilterCache.newFrame()
        self:prepareBatch(self:batchFor(node), nil, self.stageScale)
        self.budget:stop()
    end
    local batch = self.batches[node]

    if isOnScene then
        Backdrop.beginScene(unpack(node.color or { 0, 0, 0 }))
    end
    local startedAt = love.timer.getTime()
    self:drawPrepared(batch, nil)
    self.budget.drawing = love.timer.getTime() - startedAt
    if isOnScene then
        Backdrop.endScene()
    end
end

-- The same right now, with every shape in it: for a picture a script waits for. `color` is a color
-- matrix for all of it, or nil, and `scale` how many pixels of the picture one of the stage is.
function Renderer:drawWhole(node, color, scale)
    self.geometry:makeAll(listShapes(node, {}))
    local batch, t = Batch(), self.t
    self.geometry.isHurried = true
    self.t = 1
    batch:update(node, self.geometry, true)
    local width, height = measureTarget()
    self:prepareBatch(batch, color, scale)
    self.geometry.isHurried = false

    self:drawPrepared(batch, color)
    targetWidth, targetHeight = width, height
    love.graphics.flushBatch() -- before its textures go away
    batch:release()
    self.t = t
end

-- Draws a batch that prepareBatch went over, on the canvas or the window that is set, from a clean
-- state.
function Renderer:drawPrepared(batch, color)
    local width, height = measureTarget()
    begin(self)
    self:drawBatch(batch, color, 0)
    love.graphics.pop()
    targetWidth, targetHeight = width, height
end

-- Draws a batch in the state that `begin` and the commands left. `level` is how many masks it is
-- in.
function Renderer:drawBatch(batch, color, level)
    if #batch.commands == 0 then
        return
    end
    runCommands(self, batch, color, level)
end

-- Brings up to date the batches that are in `batch`, and makes the pictures of its objects with
-- filters, with the current transform. `scale` is how many pixels one of the stage is.
function Renderer:prepareBatch(batch, color, scale)
    local commands = batch.commands
    for i = 1, #commands do
        local command = commands[i]
        local op = command.op
        if op == "batch" or op == "filtered" then
            prepareNested(self, command, color, scale)
        end
    end
end

-- The batch of `node`, up to date.
function Renderer:batchFor(node)
    local batch = self.batches[node]
    if not batch then
        batch = Batch()
        self.batches[node] = batch
    end
    batch:update(node, self.geometry)
    return batch
end

-- Sets the color matrix of the shader of the pictures (nil for none).
function Renderer:sendColor(color)
    sendColor(self.pictureShader, color)
end

-- Adds to `list` the shapes of files that are in `node`, where they show.
function listShapes(node, list)
    if node.kind == "shape" then
        list[#list + 1] = { file = node.file, id = node.id }
    end
    for _, child in ipairs(node.children or {}) do
        if child.visible then
            listShapes(child, list)
        end
    end
    return list
end

function prepareNested(renderer, command, color, scale)
    local isFiltered = command.op == "filtered"
    local node = command.node
    love.graphics.push()
    applyPlace(command.place, renderer.t)
    if not isOutside(node) then
        local inner = Color.compose(command.color, color)
        if isFiltered then
            -- what is inside stands still in the picture
            local t = renderer.t
            renderer.t = 1
            FilterCache.prepare(renderer, node, inner, scale)
            renderer.t = t
        else
            prepareInner(renderer, node, inner, scale)
        end
    end
    love.graphics.pop()
end

-- The batch of a node in another one, unless there is no time for it in this frame.
function prepareInner(renderer, node, color, scale)
    local budget, batch = renderer.budget, renderer.batches[node]
    if batch and batch.isCompiled and not batch:isUpToDate(node, renderer.geometry) then
        batch.lateSince = budget:postpone(batch.lateSince)
        if batch.lateSince then
            return
        end
        budget:beginWork()
        batch:update(node, renderer.geometry)
        budget:endWork()
    else
        batch = renderer:batchFor(node)
    end
    renderer:prepareBatch(batch, color, scale)
end

-- Whether the last preparation serves for this frame: nothing changed, and nothing was left for
-- later. A draw at the same `t` as the last is of a movie that is stopped: what stood still since
-- then has its picture made for its place (see FilterCache.prepare), so that is not skipped.
function isPrepared(renderer, node)
    local last = renderer.prepared
    local tick, changes = DisplayObject.time()
    local version, scale, t = renderer.geometry.version, renderer.stageScale, renderer.t
    local isSame = last.node == node and last.changes == changes and last.version == version
        and last.scale == scale and last.width == targetWidth and last.height == targetHeight
        and last.t ~= t and not renderer.budget.isBehind
    last.node, last.changes, last.version = node, changes, version
    last.scale, last.width, last.height, last.t = scale, targetWidth, targetHeight, t
    renderer.budget:setTick(tick)
    return isSame
end

-- Pushes the state the commands start from, the same in `bound`.
function begin(renderer)
    love.graphics.push("all")
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setBlendMode("alpha", "premultiplied")
    love.graphics.setStencilTest()
    love.graphics.setShader(renderer.shader)
    renderer.shader:send("mode", Blend.OVER)
    bound.shader = renderer.shader
    bound.state = "alpha"
    bound.mode = Blend.OVER
    bound.level = 0
    bound.atlas, bound.paints, bound.t, bound.color = nil, nil, nil, nil
end

-- `shader` is false for the plain one of love.graphics.
function useShader(shader)
    if shader ~= bound.shader then
        love.graphics.setShader(shader or nil)
        bound.shader = shader
    end
end

function useState(state)
    if state ~= bound.state then
        love.graphics.setBlendMode(state, "premultiplied")
        bound.state = state
    end
end

-- What the shader reads of a batch.
function bindBatch(renderer, batch, color)
    local shader = renderer.shader
    useShader(shader)
    local paintTable = renderer.atlas.paintTable
    paintTable:flush()
    local atlas, paints = renderer.atlas.texture, paintTable.texture
    if bound.atlas ~= atlas then
        shader:send("atlas", atlas)
        bound.atlas = atlas
    end
    if bound.paints ~= paints then
        shader:send("paints", paints)
        bound.paints = paints
    end
    batch.instances:bind(shader)
    if bound.t ~= renderer.t then
        shader:send("mixT", renderer.t)
        bound.t = renderer.t
    end
    -- most batches have no color of their own
    if color or bound.color ~= false then
        sendColor(shader, color)
        bound.color = color or false
    end
end

-- As Shader takes a color matrix: the 4x4 part by columns, and the offsets apart.
function sendColor(shader, color)
    color = color or NO_COLOR
    for column = 1, 4 do
        for row = 1, 4 do
            columns[column][row] = color[(row - 1) * 5 + column]
        end
    end
    for row = 1, 4 do
        offsets[row] = color[row * 5]
    end
    shader:send("outerColor", "column", columns)
    shader:send("outerOffset", offsets)
end

-- The commands are described in render/batch.lua. `base` is how many masks the batch is in: the
-- levels of its commands count from there. Many batches have only other batches and pictures: the
-- shader is given what is in this one when there is a shape to draw.
function runCommands(renderer, batch, color, base)
    local shader, commands = renderer.shader, batch.commands
    local isBound = false
    local block = nil -- the one the shader counts the instances of
    for i = 1, #commands do
        local command = commands[i]
        local op = command.op
        if op == "batch" then
            drawNested(renderer, command, color, base)
            isBound = false
        elseif op == "filtered" then
            drawFiltered(renderer, command, base)
            isBound = false
        elseif op == "picture" then
            drawPicture(renderer, command, color, base)
            isBound = false
        elseif command.count > 0 then
            if not isBound then
                bindBatch(renderer, batch, color)
                isBound, block = true, nil
            end
            -- the vertices count their instances from the one the block starts at
            if command.block ~= block then
                block = command.block
                shader:send("firstInstance", block.firstInstance)
            end
            local drawable = block.drawable
            drawable:setDrawRange(command.first + 1, command.count)
            if op == "draw" then
                drawShapes(shader, drawable, command, base)
            else
                setMask(drawable, op, command.level + base)
            end
        end
    end
end

function drawNested(renderer, command, color, base)
    local node = command.node
    love.graphics.push()
    applyPlace(command.place, renderer.t)
    if isOutside(node) then
        love.graphics.pop()
        return
    end
    local batch, t = renderer.batches[node], renderer.t
    if not batch then
        batch = renderer:batchFor(node)
        renderer.budget.isBehind = true -- it came in sight just now: what is in it is not prepared
    end
    if batch.lateSince then
        renderer.t = 1 -- where the tick it is of left it
    end
    renderer:drawBatch(batch, Color.compose(command.color, color), command.level + base)
    renderer.t = t
    love.graphics.pop()
end

function drawFiltered(renderer, command, base)
    love.graphics.push()
    applyPlace(command.place, renderer.t)
    local canvas, x, y, scale = FilterCache.pictureOf(command.node)
    if canvas then
        setLevel(command.level + base)
        love.graphics.origin()
        drawComposite(renderer, canvas, x, y, scale, Blend.passesOfPicture(command.blend))
    end
    love.graphics.pop()
end

-- Puts a picture with filters on what is drawn to, once for each pass of its blend.
function drawComposite(renderer, canvas, x, y, scale, passes)
    local shader = renderer.compositeShader
    if passes[1].needsBackdrop then
        local width, height = canvas:getDimensions()
        local copy = Backdrop.copy(x, y, x + width * scale, y + height * scale)
        if copy then
            shader:send("backdrop", copy)
        end
    end
    for _, pass in ipairs(passes) do
        useState(pass.state)
        if pass.mode == Blend.OVER then
            useShader(false) -- as it is
        else
            useShader(shader)
            shader:send("mode", pass.mode)
        end
        love.graphics.draw(canvas, x, y, 0, scale, scale)
    end
end

function drawPicture(renderer, command, color, base)
    local texture, density = command.node:sharpTexture()
    if not texture then
        return
    end
    setLevel(command.level + base)
    useState("alpha")

    love.graphics.push()
    applyPlace(command.place, renderer.t)
    useShader(renderer.pictureShader)
    sendColor(renderer.pictureShader, Color.compose(command.color, color))
    love.graphics.draw(texture, 0, 0, 0, 1 / density)
    love.graphics.pop()
end

-- Goes to the coordinates of a command, on its way from the tick before to this one. As the shader
-- does (render/shader.lua): each axis turns and grows by itself. `place` has the two matrices, see
-- render/matrixstack.lua.
function applyPlace(place, t)
    local a, b, c, d = place[7], place[8], place[9], place[10]
    local tx, ty = place[11], place[12]
    if t < 1 then
        tx = place[5] + (tx - place[5]) * t
        ty = place[6] + (ty - place[6]) * t
        if a ~= place[1] or b ~= place[2] or c ~= place[3] or d ~= place[4] then
            a, b, c, d = Affine.mix(place[1], place[2], place[3], place[4], a, b, c, d, t)
        end
    end
    transform:setMatrix(
        a, c, 0, tx,
        b, d, 0, ty,
        0, 0, 1, 0,
        0, 0, 0, 1)
    love.graphics.applyTransform(transform)
end

-- Whether nothing of a node can be on what is being drawn to.
function isOutside(node)
    local x0, y0, x1, y1 = node:bounds()
    if not x0 then
        return true
    end
    local left, top, right, bottom = screenBox(x0, y0, x1, y1)
    return right < -OUTSIDE_MARGIN or left > targetWidth + OUTSIDE_MARGIN
        or bottom < -OUTSIDE_MARGIN or top > targetHeight + OUTSIDE_MARGIN
end

-- Reads the size of what is being drawn to, and answers the one it had.
function measureTarget()
    local width, height = targetWidth, targetHeight
    local canvas = Backdrop.currentCanvas()
    if canvas then
        targetWidth, targetHeight = canvas:getDimensions()
    else
        targetWidth, targetHeight = love.graphics.getDimensions()
    end
    return width, height
end

-- A rectangle of the current coordinates -> the box around it in pixels of what is drawn to.
function screenBox(x0, y0, x1, y1)
    local ax, ay = love.graphics.transformPoint(x0, y0)
    local bx, by = love.graphics.transformPoint(x1, y0)
    local cx, cy = love.graphics.transformPoint(x1, y1)
    local dx, dy = love.graphics.transformPoint(x0, y1)
    return math.min(ax, bx, cx, dx), math.min(ay, by, cy, dy),
        math.max(ax, bx, cx, dx), math.max(ay, by, cy, dy)
end

-- Draws the triangles of a "draw" command, once for each pass of its blend.
function drawShapes(shader, drawable, command, base)
    setLevel(command.level + base)
    for _, pass in ipairs(command.passes) do
        if pass.needsBackdrop then
            local copy = copyUnder(command.box)
            if copy then
                shader:send("backdrop", copy)
            end
        end
        useState(pass.state)
        if pass.mode ~= bound.mode then
            shader:send("mode", pass.mode)
            bound.mode = pass.mode
        end
        love.graphics.draw(drawable)
    end
end

-- A copy of what is under `box`, a rectangle of the current coordinates.
function copyUnder(box)
    local left, top, right, bottom = screenBox(box[1], box[2], box[3], box[4])
    return Backdrop.copy(left - COPY_MARGIN, top - COPY_MARGIN,
        right + COPY_MARGIN, bottom + COPY_MARGIN)
end

-- What comes next is only seen where the stencil counts `level` masks.
function setLevel(level)
    if level == bound.level then
        return
    end
    if level > 0 then
        love.graphics.setStencilTest("equal", level)
    else
        love.graphics.setStencilTest()
    end
    bound.level = level
end

-- The stencil counts the masks a pixel is in. The first one writes its number and is taken away by
-- clearing, which is cheaper; the ones inside it add one and take it back.
function setMask(drawable, op, level)
    -- the mask is written whole, whatever the stencil has
    love.graphics.setStencilTest()
    bound.level = 0

    -- add it, or take it away
    maskDrawable = drawable
    local isPush = op == "push"
    local isFirst = level <= 1
    if isPush and isFirst then
        love.graphics.stencil(drawMask, "replace", 1, true)
    elseif isPush then
        love.graphics.stencil(drawMask, "increment", 0, true)
    elseif isFirst then
        love.graphics.clear(false, true, false)
    else
        love.graphics.stencil(drawMask, "decrement", 0, true)
    end
    maskDrawable = nil
end

function drawMask()
    love.graphics.draw(maskDrawable)
end

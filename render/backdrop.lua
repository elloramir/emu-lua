-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What is under the shape being drawn, for the blends of Flash that the blend state cannot do
-- (overlay, difference, invert): a copy of the canvas that is set, that their shaders read.
-- A frame is drawn on the canvases of the scene, as the window cannot be read.
-- Reference: https://love2d.org/wiki/love.graphics.setCanvas
Backdrop = {}

local copies = {} -- "width x height" -> { canvas, framebuffer }
-- canvas -> the framebuffer love.graphics made to draw on it
local framebuffers = setmetatable({}, { __mode = "k" })

local scene, stencil -- canvases, as big as the window
local sceneSamples -- what the user had chosen when they were made
local sceneSetup -- both, as love.graphics.setCanvas takes them

local copyOf, framebufferOf, makeScene

-- A picture of what was drawn so far on the canvas that is set, nil on the window. Only the pixels
-- of the rectangle from x0, y0 to x1, y1 are sure to be in it: they are all that is copied, and
-- the canvas is not left, which would resolve the samples of the whole of it each time.
function Backdrop.copy(x0, y0, x1, y1)
    local target = Backdrop.currentCanvas()
    if not target then
        return nil
    end

    -- the pixels of the canvas that the rectangle touches
    local width, height = target:getDimensions()
    x0, y0 = math.max(0, math.floor(x0)), math.max(0, math.floor(y0))
    x1, y1 = math.min(width, math.ceil(x1)), math.min(height, math.ceil(y1))

    local copy = copyOf(width, height)
    if x0 < x1 and y0 < y1 then
        love.graphics.flushBatch()
        Framebuffer.copy(framebufferOf(target), copy.framebuffer, x0, y0, x1, y1)
    end
    return copy.canvas
end

-- To call after setting a canvas with a stencil that love.graphics lends (`stencil = true`): it can
-- be another each time, and then so is the framebuffer.
function Backdrop.forgetFramebuffer(canvas)
    framebuffers[canvas] = nil
end

-- Samples of a canvas that shapes are drawn on: what the user chose, or what the GPU can.
function Backdrop.samples()
    return math.min(Settings.samples, love.graphics.getSystemLimits().canvasmsaa)
end

-- Sets the canvases of the scene, painted with the color of the stage, until Backdrop.endScene.
function Backdrop.beginScene(r, g, b)
    local width, height = love.graphics.getDimensions()
    if not Backdrop.hasScene() then
        makeScene(width, height)
    end
    love.graphics.push("all")
    love.graphics.setCanvas(sceneSetup)

    -- the scissor is counted from the other side on a canvas: set it again
    local x, y, w, h = love.graphics.getScissor()
    love.graphics.setScissor()
    love.graphics.clear(0, 0, 0, 1) -- around the stage
    if x then
        love.graphics.setScissor(x, y, w, h)
    end
    love.graphics.clear(r, g, b, 1)
end

-- Goes back to the window and puts the scene on it.
function Backdrop.endScene()
    -- leaving the canvas with the scissor of the stage would resolve only what is inside it
    love.graphics.setScissor()
    love.graphics.setCanvas()
    love.graphics.pop()
    Backdrop.showScene()
end

-- Whether there is a scene that serves for the window as it is.
function Backdrop.hasScene()
    local width, height = love.graphics.getDimensions()
    return scene ~= nil and scene:getWidth() == width and scene:getHeight() == height
        and sceneSamples == Settings.samples
end

-- Puts the last scene on the window.
function Backdrop.showScene()
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setBlendMode("replace", "premultiplied")
    love.graphics.draw(scene)
    love.graphics.pop()
end

-- The canvas set now, nil for the window. One that was set with a stencil comes back as the table
-- it was set with.
function Backdrop.currentCanvas()
    local canvas = love.graphics.getCanvas()
    while type(canvas) == "table" do
        canvas = canvas[1]
    end
    return canvas
end

-- A canvas of that size to copy to, with the framebuffer love.graphics makes when it is set.
function copyOf(width, height)
    local key = width .. "x" .. height
    local copy = copies[key]
    if not copy then
        copy = { canvas = love.graphics.newCanvas(width, height, { dpiscale = 1 }) }
        love.graphics.push("all")
        love.graphics.setCanvas(copy.canvas)
        copy.framebuffer = Framebuffer.current()
        love.graphics.pop()
        copies[key] = copy
    end
    return copy
end

-- The framebuffer of `canvas`, the one that is set.
function framebufferOf(canvas)
    local framebuffer = framebuffers[canvas]
    if not framebuffer then
        framebuffer = Framebuffer.current()
        framebuffers[canvas] = framebuffer
    end
    return framebuffer
end

-- The stencil is a canvas of its own: a temporary one is lost when the canvas changes, and the
-- masks with it.
function makeScene(width, height)
    if scene then
        scene:release()
        stencil:release()
    end
    local msaa = Backdrop.samples()
    sceneSamples = Settings.samples
    scene = love.graphics.newCanvas(width, height, { msaa = msaa, dpiscale = 1 })
    stencil = love.graphics.newCanvas(width, height,
        { format = "stencil8", msaa = msaa, dpiscale = 1 })
    sceneSetup = { scene, depthstencil = stencil }
end

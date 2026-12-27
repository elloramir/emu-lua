-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What is under the shape being drawn, for the blends of Flash that the blend state cannot do
-- (overlay, difference, invert): a copy of the canvas that is set, that their shaders read.
-- A frame is drawn on the canvases of the scene, as the window cannot be read.
Backdrop = {}

local copies = {} -- "width x height" -> canvas

local scene, stencil -- canvases, as big as the window
local sceneSamples -- what the user had chosen when they were made

local copyOf, makeScene

-- A picture of what was drawn so far on the canvas that is set, nil on the window. Only the pixels
-- of the rectangle from x0, y0 to x1, y1 are sure to be in it: they are all that is copied, and
-- the canvas is not left, which would resolve the samples of the whole of it each time.
function Backdrop.copy(x0, y0, x1, y1)
    local target = Draw.canvas()
    if not target then
        return nil
    end

    -- the pixels of the canvas that the rectangle touches
    local width, height = target:size()
    x0, y0 = math.max(0, math.floor(x0)), math.max(0, math.floor(y0))
    x1, y1 = math.min(width, math.ceil(x1)), math.min(height, math.ceil(y1))

    local copy = copyOf(width, height)
    if x0 < x1 and y0 < y1 then
        Draw.copyTo(copy, x0, y0, x1, y1)
    end
    return copy
end

-- Samples of a canvas that shapes are drawn on: what the user chose, or what the GPU can.
function Backdrop.samples()
    return math.min(Settings.samples, Native.emu_max_samples())
end

-- Sets the canvases of the scene, painted with the color of the stage, until Backdrop.endScene.
function Backdrop.beginScene(r, g, b)
    local width, height = Window.size()
    if not Backdrop.hasScene() then
        makeScene(width, height)
    end
    Draw.push()
    Draw.setCanvas(scene, stencil)

    -- around the stage, that has the scissor
    Draw.push()
    Draw.setScissor()
    Draw.clear(0, 0, 0, 1)
    Draw.pop()
    Draw.clear(r, g, b, 1)
end

-- Goes back to the window and puts the scene on it.
function Backdrop.endScene()
    Draw.pop()
    Backdrop.showScene()
end

-- Whether there is a scene that serves for the window as it is.
function Backdrop.hasScene()
    local width, height = Window.size()
    return scene ~= nil and scene.width == width and scene.height == height
        and sceneSamples == Settings.samples
end

-- Puts the last scene on the window.
function Backdrop.showScene()
    Draw.push()
    Draw.origin()
    Draw.setScissor()
    Draw.setColor(1, 1, 1, 1)
    Draw.setBlend("replace")
    Draw.texture(scene)
    Draw.pop()
end

-- A canvas of that size to copy to.
function copyOf(width, height)
    local key = width .. "x" .. height
    local copy = copies[key]
    if not copy then
        copy = Canvas(width, height)
        copies[key] = copy
    end
    return copy
end

-- The stencil is a canvas of its own: a temporary one is lost when the canvas changes, and the
-- masks with it.
function makeScene(width, height)
    if scene then
        scene:release()
        stencil:release()
    end
    local samples = Backdrop.samples()
    sceneSamples = Settings.samples
    scene = Canvas(width, height, { samples = samples })
    stencil = Canvas(width, height, { samples = samples, isStencil = true })
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.Stage: the top of the display list, and what a script asks of the window. The node
-- is as big as the movie asks for, and is always drawn whole in the middle of the window: the
-- scaleMode and the align of the scripts are only kept.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/Stage.html
Stage = DisplayObjectContainer:extend()

Stage.kind = "stage"

local rawget = rawget

local NULL = AVMValues.NULL

-- What it has before the movie says its own: the size of the window (conf.lua) and the frame rate
-- that Flash gives to a new file.
local WIDTH, HEIGHT, FRAME_RATE = 960, 550, 24

Stage.marginTop = 0 -- pixels on top of the window that are not for the movie

local MIN_RATE, MAX_RATE = 0.01, 1000 -- frames a second that Flash takes

function Stage:new(width, height, frameRate)
    Stage.super.new(self)
    self.stageWidth = width or WIDTH -- in its own pixels: those of the window are more or less
    self.stageHeight = height or HEIGHT
    self.frameRate = frameRate or FRAME_RATE -- frames per second
    self.color = { 0, 0, 0 }
    self.isBatch = true -- nothing above it to tell
end

-- Scale, left and top that make it as big as fits in the window, centered.
function Stage:fit()
    local width, height = love.graphics.getDimensions()
    height = math.max(1, height - Stage.marginTop)
    local scale = math.min(width / self.stageWidth, height / self.stageHeight)
    local left = math.floor((width - self.stageWidth * scale) / 2)
    local top = Stage.marginTop + math.floor((height - self.stageHeight * scale) / 2)
    return scale, left, top
end

-- A point of the window -> of the stage.
function Stage:fromWindow(x, y)
    local scale, left, top = self:fit()
    return (x - left) / scale, (y - top) / scale
end

-- `t` is how far the time is into the next frame: see Renderer:draw.
function Stage:draw(t)
    local scale, left, top = self:fit()
    local r, g, b = unpack(self.color)
    love.graphics.push("all")
    love.graphics.setScissor(left, top, math.ceil(self.stageWidth * scale),
        math.ceil(self.stageHeight * scale))
    love.graphics.clear(r, g, b, 1)
    love.graphics.translate(left, top)
    love.graphics.scale(scale)
    local renderer = Renderer.shared()
    renderer.stageScale = scale
    renderer:draw(self, t)
    love.graphics.pop()
end

-- What the scripts see.

local methods, getters, setters = {}, {}, {}

local newNode

function getters.displayState()
    return love.window.getFullscreen() and "fullScreenInteractive" or "normal"
end

function setters.displayState(_, value)
    love.window.setFullscreen(value ~= "normal", "desktop")
end

-- The size of the movie, whatever that of the window is.
function getters.stageWidth(this)
    return rawget(this, "__node").stageWidth
end

function setters.stageWidth()
end

function getters.stageHeight(this)
    return rawget(this, "__node").stageHeight
end

function setters.stageHeight()
end

function getters.fullScreenWidth()
    local width = love.window.getDesktopDimensions()
    return width
end

function getters.fullScreenHeight()
    local _, height = love.window.getDesktopDimensions()
    return height
end

function getters.frameRate(this)
    return rawget(this, "__node").frameRate
end

function setters.frameRate(this, value)
    local rate = AVMValues.number(value)
    rawget(this, "__node").frameRate = math.max(MIN_RATE, math.min(MAX_RATE, rate))
end

function getters.focus()
    return Script.of(Focus.current)
end

function setters.focus(_, value)
    Focus.set(Script.node(value))
end

function getters.color()
    return 0
end

function setters.color(this, value)
    rawget(this, "__node").color = { Color.fromHex(value) }
end

function getters.contentsScaleFactor()
    return 1
end

function getters.wmodeGPU()
    return false
end

-- Asks for the `render` event at the end of the tick.
function methods.invalidate()
    Player.isRendering = true
end

function methods.isFocusInaccessible()
    return false
end

function methods.assignFocus(_, object)
    Focus.set(Script.node(object))
end

function newNode()
    return Stage()
end

Bridge.Stage = {
    slots = {
        scaleMode = { "String", "noScale" },
        align = { "String", "TL" },
        quality = { "String", "HIGH" },
        stageFocusRect = { "Boolean", false },
        showDefaultContextMenu = { "Boolean", true },
        fullScreenSourceRect = { "object", NULL },
    },
    methods = methods,
    getters = getters,
    setters = setters,
    newNode = newNode,
}

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.Sprite: a container that can be drawn in, dragged and used as a button. It has no
-- node of its own: a DisplayObjectContainer does, and gets the fields `buttonMode`, `useHandCursor`
-- (both read by Pointer) and `hitArea`, nil until a script writes them.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/Sprite.html
local rawget, rawset = rawget, rawset

local NULL = AVMValues.NULL

local media = AVMNatives.package("flash.media")

local methods, getters, setters = {}, {}, {}

local newNode

getters.graphics = Graphics.of

function getters.buttonMode(this)
    return rawget(this, "__node").buttonMode or false
end

function setters.buttonMode(this, value)
    rawget(this, "__node").buttonMode = AVMValues.truthy(value)
end

function getters.useHandCursor(this)
    return rawget(this, "__node").useHandCursor ~= false
end

function setters.useHandCursor(this, value)
    rawget(this, "__node").useHandCursor = AVMValues.truthy(value)
end

-- Only kept: the pointer still finds the sprite by its own shape (player/input/pointer.lua).
function getters.hitArea(this)
    return Script.of(rawget(this, "__node").hitArea)
end

function setters.hitArea(this, value)
    rawget(this, "__node").hitArea = Script.node(value)
end

-- Always null: nothing looks at what is under a sprite that is dragged.
function getters.dropTarget()
    return NULL
end

function getters.soundTransform(this)
    return rawget(this, "__sound") or AVMClass.construct(media.SoundTransform)
end

function setters.soundTransform(this, value)
    rawset(this, "__sound", value)
end

-- `bounds` is a Rectangle in the coordinates of the parent, null for no limit.
function methods.startDrag(this, isCentered, bounds)
    Pointer.startDrag(rawget(this, "__node"), isCentered, Rectangle.plain(bounds))
end

-- There is only one drag at a time: it ends whoever is asked.
function methods.stopDrag()
    Pointer.stopDrag()
end

function newNode(traits)
    return Script.nodeFor(traits, DisplayObjectContainer)
end

Bridge.Sprite = {
    methods = methods,
    getters = getters,
    setters = setters,
    newNode = newNode,
    kindOfNode = "container",
}

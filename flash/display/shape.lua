-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.Shape: something to draw in and nothing else. For the scripts, the shapes that a
-- file places are of this class too (see BASES in player/script.lua), but their node is a
-- GraphicShape.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/Shape.html
Shape = DisplayObject:extend()

Shape.kind = "drawing"

local newNode

function Shape:new()
    Shape.super.new(self)
    self.graphics = nil -- made when a script asks for it
end

function Shape:contentBounds()
    if not self.graphics then
        return nil
    end
    return self.graphics:bounds()
end

function Shape:contains(x, y)
    return self.graphics ~= nil and self.graphics:contains(x, y)
end

-- What the scripts see.

function newNode(traits)
    return Script.nodeFor(traits, Shape)
end

Bridge.Shape = {
    getters = { graphics = Graphics.of },
    newNode = newNode,
}

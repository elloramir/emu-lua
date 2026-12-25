-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.Bitmap: shows a picture, of a file or of a script. Its node only knows the pixels
-- (player/display/bitmappixels.lua); the object of a script has the BitmapData in `__data`.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/Bitmap.html
Bitmap = DisplayObject:extend()

Bitmap.kind = "bitmap"

local rawget, rawset = rawget, rawset

local NULL = AVMValues.NULL

local display = AVMNatives.package("flash.display")

function Bitmap:new(movie, id)
    Bitmap.super.new(self, movie, id)
    self.pixels = id and movie and BitmapPixels.ofFile(movie.file, id) or nil
end

function Bitmap:setPixels(pixels)
    self.pixels = pixels
    self:changed()
end

-- What to draw, and how many of its pixels are one of the picture. Nil when there is nothing.
function Bitmap:sharpTexture()
    if not self.pixels then
        return nil
    end
    return self.pixels:sharpTexture()
end

function Bitmap:contentBounds()
    if not self.pixels then
        return nil
    end
    return 0, 0, self.pixels.width, self.pixels.height
end

-- What the scripts see.

local getters, setters = {}, {}

local init, newNode

-- One placed by a file has pixels and no BitmapData, until a script asks for it.
function getters.bitmapData(this)
    local data = rawget(this, "__data")
    local node = rawget(this, "__node")
    if not data and node.pixels then
        data = AVMClass.allocate(AVMClass.traitsOf(display.BitmapData))
        rawset(data, "__pixels", node.pixels)
        rawset(this, "__data", data)
    end
    return data or NULL
end

function setters.bitmapData(this, value)
    rawset(this, "__data", value)
    local pixels = nil
    if value ~= NULL then
        pixels = rawget(value, "__pixels")
    end
    rawget(this, "__node"):setPixels(pixels)
end

-- pixelSnapping and smoothing are only kept: a picture is always drawn smooth and where it is,
-- not on whole pixels.
function init(this, data, pixelSnapping, smoothing)
    if data ~= nil then
        this.bitmapData = data
    end
    this.pixelSnapping = pixelSnapping or "auto"
    this.smoothing = smoothing or false
end

function newNode()
    return Bitmap()
end

Bridge.Bitmap = {
    slots = { pixelSnapping = { "String", "auto" }, smoothing = { "Boolean", false } },
    init = init,
    getters = getters,
    setters = setters,
    newNode = newNode,
}

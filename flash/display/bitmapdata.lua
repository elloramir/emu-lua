-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.BitmapData: a picture that a script reads and changes. Its pixels are a
-- BitmapPixels (player/display/bitmappixels.lua) in `__pixels`, and colors are 0xAARRGGBB.
--
-- Drawing is done by the GPU, and pixels are read and set in memory.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/BitmapData.html
local rawget, rawset = rawget, rawset
local min, max, floor = math.min, math.max, math.floor

local NULL = AVMValues.NULL
local WHITE = 0xFFFFFFFF
local ALL_BITS = 0xFFFFFFFF
local uint = AVMValues.uint

-- The operations of `threshold`.
local COMPARE = {}

COMPARE["<"] = function(a, b)
    return a < b
end

COMPARE["<="] = function(a, b)
    return a <= b
end

COMPARE[">"] = function(a, b)
    return a > b
end

COMPARE[">="] = function(a, b)
    return a >= b
end

COMPARE["=="] = function(a, b)
    return a == b
end

COMPARE["!="] = function(a, b)
    return a ~= b
end

local display = AVMNatives.package("flash.display")

-- What changePixel does to the colors: 4 factors and 4 offsets. mapPixels gives its function no
-- context, so it is left here for it.
local colorChange = nil

local methods, getters = {}, {}

local allocate, init, sizedPixels, throwInvalid, drawSource, drawPiece, changePixel, maskedBits

function getters.width(this)
    return sizedPixels(this).width
end

function getters.height(this)
    return sizedPixels(this).height
end

function getters.rect(this)
    local pixels = rawget(this, "__pixels")
    return Rectangle.of(0, 0, pixels.width, pixels.height)
end

function getters.transparent(this)
    return rawget(this, "__pixels").isTransparent
end

function methods.clone(this)
    local pixels = rawget(this, "__pixels")
    local copy = AVMClass.construct(display.BitmapData, pixels.width, pixels.height,
        pixels.isTransparent, 0)
    rawget(copy, "__pixels"):draw(BitmapPixels.replaceWith, pixels:texture())
    return copy
end

function methods.dispose(this)
    rawget(this, "__pixels"):dispose()
end

-- They only hold back the Bitmaps that show it, until all the changes are made.
function methods.lock()
end

function methods.unlock()
end

-- Drawing.

-- `source` is a display object or another BitmapData. The blendMode (the argument without a name)
-- and the smoothing that comes after `clip` are ignored: it is always drawn over what is there,
-- smooth.
function methods.draw(this, source, matrix, colorTransform, _, clip)
    local request = {
        source = source,
        node = Script.node(source),
        matrix = Matrix.plain(matrix),
        color = ColorTransform.plain(colorTransform),
        clip = clip ~= NULL and clip or nil,
    }
    local pixels = rawget(this, "__pixels")
    if request.node then
        pixels:drawSharp(drawSource, request)
    else
        pixels:draw(drawSource, request)
    end
end

function methods.fillRect(this, rect, color)
    rawget(this, "__pixels"):fill(rect.x, rect.y, rect.width, rect.height, uint(color))
end

-- The alphaBitmap, alphaPoint and mergeAlpha that scripts can give after `point` are ignored: the
-- pixels are always blended with what is there, as with a true mergeAlpha.
function methods.copyPixels(this, source, rect, point)
    local from = rawget(source, "__pixels")
    rawget(this, "__pixels"):draw(drawPiece, {
        pixels = from, texture = from:texture(), rect = rect, point = point,
    })
end

function methods.applyFilter(this, source, rect, point, filter)
    local plain = Filters.plainOne(filter)
    if plain then
        rawget(this, "__pixels"):filter(rawget(source, "__pixels"), rect.x, rect.y, rect.width,
            rect.height, point.x, point.y, plain)
    end
end

function methods.scroll(this, x, y)
    rawget(this, "__pixels"):scroll(AVMValues.int(x), AVMValues.int(y))
end

-- Pixel by pixel.

function methods.getPixel(this, x, y)
    return rawget(this, "__pixels"):get(x, y) % 2 ^ 24
end

function methods.getPixel32(this, x, y)
    return rawget(this, "__pixels"):get(x, y)
end

function methods.setPixel(this, x, y, color)
    rawget(this, "__pixels"):set(x, y, uint(color), false)
end

function methods.setPixel32(this, x, y, color)
    rawget(this, "__pixels"):set(x, y, uint(color), true)
end

-- The colors of a rectangle, row by row, as a Vector.<uint>, without what is out of the picture.
function methods.getVector(this, rect)
    local pixels = sizedPixels(this)
    local x0, y0 = max(0, floor(rect.x)), max(0, floor(rect.y))
    local x1 = min(pixels.width, floor(rect.x + rect.width))
    local y1 = min(pixels.height, floor(rect.y + rect.height))

    local vector, length = AVMClass.construct(AVMVector.of(AVMNatives.packages[""].uint)), 0
    for y = y0, y1 - 1 do
        for x = x0, x1 - 1 do
            vector[length] = pixels:get(x, y)
            length = length + 1
        end
    end
    vector.length = length
    return vector
end

-- Paints with `color` the pixels of `rect` of `source` that pass "pixel <operation> threshold",
-- both seen through `mask`, and answers how many did. `copies` has the others copied as they are.
function methods.threshold(this, source, rect, point, operation, threshold, color, mask, copies)
    local from, to = rawget(source, "__pixels"), rawget(this, "__pixels")
    local compare = COMPARE[operation]
    mask = mask == nil and ALL_BITS or uint(mask)
    color, threshold = uint(color or 0), maskedBits(threshold, mask)

    local painted = 0
    for y = 0, rect.height - 1 do
        for x = 0, rect.width - 1 do
            local value = from:get(rect.x + x, rect.y + y)
            if compare(maskedBits(value, mask), threshold) then
                to:set(point.x + x, point.y + y, color, true)
                painted = painted + 1
            elseif copies then
                to:set(point.x + x, point.y + y, value, true)
            end
        end
    end
    return painted
end

function methods.colorTransform(this, rect, transform)
    colorChange = ColorTransform.plain(transform)
    if not colorChange then
        return
    end
    rawget(this, "__pixels"):mapPixels(changePixel, floor(rect.x), floor(rect.y),
        floor(rect.width), floor(rect.height))
end

-- It does not look for the color: the answer is always the whole picture.
function methods.getColorBoundsRect(this)
    return this.rect
end

-- Only against a point.
function methods.hitTest(this, point, alpha, other)
    local x, y = other.x - point.x, other.y - point.y
    return floor(rawget(this, "__pixels"):get(x, y) / 2 ^ 24) >= alpha
end

-- The pixels of one that still has a size: after `dispose` it is an error to ask for it.
function sizedPixels(this)
    local pixels = rawget(this, "__pixels")
    if pixels.isDisposed then
        throwInvalid()
    end
    return pixels
end

function throwInvalid()
    AVMRuntime.throw("ArgumentError", 2015, "Invalid BitmapData.")
end

-- For BitmapPixels:draw and drawSharp, which set the canvas: { source, node, matrix, color, clip },
-- all but the first can be nil. The node is of a display object, and the density comes with it.
function drawSource(request, density)
    local matrix, source, clip = request.matrix, request.source, request.clip
    density = density or 1
    -- the scissor is of the canvas: the matrix does not move it
    if clip then
        love.graphics.setScissor(clip.x * density, clip.y * density,
            max(0, clip.width) * density, max(0, clip.height) * density)
    end
    love.graphics.scale(density)
    if matrix then
        love.graphics.applyTransform(love.math.newTransform():setMatrix(
            matrix.a, matrix.c, 0, matrix.tx, matrix.b, matrix.d, 0, matrix.ty,
            0, 0, 1, 0, 0, 0, 0, 1))
    end

    -- a display object
    if request.node then
        local color = request.color and Color.ofTransform(request.color)
        Renderer.shared():drawWhole(request.node, color, density)
        return
    end

    -- another picture: of the change of colors it only takes the factors
    local pixels = rawget(source, "__pixels")
    if not pixels or pixels.isDisposed then
        return
    end
    love.graphics.setBlendMode("alpha", "premultiplied")
    local m = request.color
    if m then
        love.graphics.setColor(m[1] * m[4], m[2] * m[4], m[3] * m[4], m[4])
    end
    love.graphics.draw(pixels:texture())
end

-- The same for copyPixels: the rectangle `rect` of a texture, at `point`.
function drawPiece(request)
    local pixels, rect, point = request.pixels, request.rect, request.point
    local quad = love.graphics.newQuad(rect.x, rect.y, rect.width, rect.height, pixels.width,
        pixels.height)
    love.graphics.setBlendMode("alpha", "premultiplied")
    love.graphics.draw(request.texture, quad, point.x, point.y)
end

-- For BitmapPixels:mapPixels. The pixels are premultiplied, and a script means its colors as they
-- are.
function changePixel(_, _, r, g, b, a)
    if a > 0 then
        r, g, b = r / a, g / a, b / a
    end
    local m = colorChange
    r, g, b = r * m[1] + m[5], g * m[2] + m[6], b * m[3] + m[7]
    a = max(0, min(1, a * m[4] + m[8]))
    return max(0, min(1, r)) * a, max(0, min(1, g)) * a, max(0, min(1, b)) * a, a
end

-- The bits of `value` that `mask` lets through, as a number that is never negative: those of `bit`
-- have a sign.
function maskedBits(value, mask)
    return bit.band(value, mask) % 2 ^ 32
end

-- One whose class is linked to a picture of a file has its pixels before the constructor runs.
function allocate(this, traits)
    local symbol = Movie.symbolOf(traits)
    if symbol then
        rawset(this, "__pixels", BitmapPixels.ofFile(symbol.movie.file, symbol.id))
    end
end

function init(this, width, height, isTransparent, color)
    if rawget(this, "__pixels") then
        return
    end
    if not (width and height and width >= 1 and height >= 1) then
        throwInvalid()
    end
    color = color == nil and WHITE or uint(color)
    rawset(this, "__pixels", BitmapPixels(width, height, isTransparent ~= false, color))
end

Bridge.BitmapData = {
    allocate = allocate,
    init = init,
    methods = methods,
    getters = getters,
}

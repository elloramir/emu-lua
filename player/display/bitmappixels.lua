-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A picture: of a file, or a canvas that a script draws in (flash.display.BitmapData). It is only
-- read back from the GPU when a script asks for a pixel.
--
-- What is true is in the canvas, with premultiplied colors. `data` is a copy of it in memory: it is
-- thrown away when the canvas changes, and pixels set in it (`isDataNewer`) go to the canvas the
-- next time it is used.
-- Reference: https://github.com/ruffle-rs/ruffle/blob/master/core/src/bitmap/bitmap_data.rs
BitmapPixels = Object:extend()

local MAX_SAMPLED = 2048 -- a bigger canvas has no antialiasing of its own
local MAX_SIDE = 4096 -- of a canvas with more pixels than the script asked for
local MAX_SPARE = 2 -- the density kept for a window that can still grow

local windowDensity, paint, fillAll, drawImage, setTarget, leaveTarget, colorOf, codeOf

function BitmapPixels:new(width, height, isTransparent, color)
    self.width = math.max(1, math.floor(width))
    self.height = math.max(1, math.floor(height))
    self.isTransparent = isTransparent
    self.canvas = nil -- made at the first use
    self.density = 1 -- pixels of the canvas to one of the script, on each side: see `drawSharp`
    self.image = nil -- of a file, instead of the canvas
    self.data = nil -- a copy of the pixels in memory, while nothing changes them
    self.isDataNewer = false -- pixels were set in the copy and not in the canvas yet
    self.color = color -- 0xAARRGGBB, what the canvas starts with
    self.isDisposed = false
end

-- The picture `id` of a file, nil when it can not be read. The same one every time.
function BitmapPixels.ofFile(file, id)
    file.pictures = file.pictures or {}
    local pixels = file.pictures[id]
    if pixels == nil then
        local image = file:bitmap(id)
        if image then
            pixels = BitmapPixels(image:getWidth(), image:getHeight(), true, 0)
            pixels.image = image
        end
        file.pictures[id] = pixels or false
    end
    return pixels or nil
end

-- What to draw, with premultiplied colors, one pixel for each one of the script. Nil after
-- `dispose`.
function BitmapPixels:texture()
    self:flatten()
    return (self:sharpTexture())
end

-- The same with all the pixels there are, and the density. For who only shows the picture.
function BitmapPixels:sharpTexture()
    if self.isDisposed then
        return nil
    end
    if not self.canvas or self.isDataNewer then
        self:upload()
    end
    return self.canvas, self.density
end

-- Runs fn(context, density) with a canvas that can have more pixels, `density` to one of the
-- script: for objects of the screen. In a window bigger than the stage, a movie that keeps its
-- background as a picture would show it blurred, as the stage never tells that it was stretched.
-- So a new canvas gets the pixels that the window has, until somebody asks for the pixels
-- themselves.
function BitmapPixels:drawSharp(fn, context)
    if not self.canvas and not self.image and not self.data then
        local density = windowDensity()
        if math.max(self.width, self.height) * density <= MAX_SIDE then
            self.density = density
        end
    end
    self:upload()
    paint(self, fn, context, self.density)
    self:touch()
end

-- Goes back to one pixel for each one of the script.
function BitmapPixels:flatten()
    if self.density == 1 then
        return
    end
    local sharp, density = self.canvas, self.density
    self.canvas, self.density = nil, 1
    if sharp then
        self:upload()
        setTarget(self.canvas)
        love.graphics.draw(sharp, 0, 0, 0, 1 / density)
        leaveTarget()
        sharp:release()
    end
end

-- Brings the canvas up to date: makes it if there is none, and puts in it the pixels that were only
-- set in memory. Does nothing after `dispose`.
function BitmapPixels:upload()
    if self.isDisposed then
        return
    end
    if not self.canvas then
        local width = math.ceil(self.width * self.density)
        local height = math.ceil(self.height * self.density)
        local isSmall = width <= MAX_SAMPLED and height <= MAX_SAMPLED
        self.canvas = love.graphics.newCanvas(width, height,
            { msaa = isSmall and Backdrop.samples() or 0, dpiscale = 1 })
        paint(self, fillAll, self)
        if self.image then
            paint(self, drawImage, self.image)
        end
    end
    if self.isDataNewer then
        self.isDataNewer = false
        local image = love.graphics.newImage(self.data)
        paint(self, BitmapPixels.replaceWith, image)
        image:release()
    end
end

-- Runs fn(context) with the canvas to draw in.
function BitmapPixels:draw(fn, context)
    self:flatten()
    -- what was set in memory goes first, and not over the drawing later
    self:upload()
    paint(self, fn, context)
    self:touch()
end

-- The canvas changed: the copy in memory is no longer true.
function BitmapPixels:touch()
    self.data = nil
end

-- For BitmapPixels:draw: another texture, with premultiplied colors, in the place of all there is.
function BitmapPixels.replaceWith(texture)
    love.graphics.setBlendMode("replace", "premultiplied")
    love.graphics.draw(texture)
end

function BitmapPixels:fill(x, y, width, height, color)
    self:flatten()
    self:upload()
    setTarget(self.canvas)
    local r, g, b, a = colorOf(color, self.isTransparent)
    love.graphics.setColor(r * a, g * a, b * a, a)
    love.graphics.rectangle("fill", x, y, width, height)
    leaveTarget()
    self:touch()
end

-- Moves what it has by x, y; what is left behind stays as it was.
function BitmapPixels:scroll(x, y)
    -- a canvas can not be drawn on itself
    local copy = FilterPass.take(self.width, self.height)
    local texture = self:texture()
    setTarget(copy)
    love.graphics.draw(texture)
    love.graphics.setCanvas(self.canvas)
    love.graphics.draw(copy, x, y)
    leaveTarget()
    FilterPass.give(copy)
    self:touch()
end

-- Puts at toX, toY the rectangle of `source` with a filter on it (see render/filterpass.lua).
-- What the filter paints around the rectangle goes there too.
function BitmapPixels:filter(source, x, y, width, height, toX, toY, filter)
    -- the rectangle, with room around it
    local padX, padY = FilterPass.reach({ filter }, 1)
    local quad = love.graphics.newQuad(x, y, width, height, source.width, source.height)
    local from = source:texture()
    local picture = FilterPass.take(math.ceil(width) + 2 * padX, math.ceil(height) + 2 * padY)
    setTarget(picture)
    love.graphics.clear(0, 0, 0, 0)
    if filter.matrix then
        local renderer = Renderer.shared()
        love.graphics.setShader(renderer.pictureShader)
        renderer:sendColor(Color.ofFilter(filter.matrix))
    end
    love.graphics.draw(from, quad, padX, padY)
    leaveTarget()

    picture = FilterPass.apply(picture, { filter }, 1)

    -- in its place
    self:flatten()
    self:upload()
    setTarget(self.canvas)
    love.graphics.draw(picture, toX - padX, toY - padY)
    leaveTarget()
    FilterPass.give(picture)
    self:touch()
end

-- The pixels in memory (a love ImageData with premultiplied colors).
function BitmapPixels:read()
    if not self.data then
        self.data = self:texture():newImageData()
    end
    return self.data
end

-- The color of a pixel as 0xAARRGGBB, 0 out of the picture.
function BitmapPixels:get(x, y)
    x, y = math.floor(x), math.floor(y)
    if self.isDisposed or x < 0 or y < 0 or x >= self.width or y >= self.height then
        return 0
    end
    return codeOf(self:read():getPixel(x, y))
end

-- `color` is 0xAARRGGBB, or 0xRRGGBB without `hasAlpha`.
function BitmapPixels:set(x, y, color, hasAlpha)
    x, y = math.floor(x), math.floor(y)
    if x < 0 or y < 0 or x >= self.width or y >= self.height then
        return
    end
    local r, g, b, a = colorOf(color, hasAlpha and self.isTransparent)
    self:read():setPixel(x, y, r * a, g * a, b * a, a)
    self.isDataNewer = true
end

-- Changes every pixel of a rectangle in memory with fn(x, y, r, g, b, a), which gets and answers
-- premultiplied colors. See https://love2d.org/wiki/ImageData:mapPixel
function BitmapPixels:mapPixels(fn, x, y, width, height)
    self:read():mapPixel(fn, x, y, width, height)
    self.isDataNewer = true
end

function BitmapPixels:dispose()
    if self.canvas then
        self.canvas:release()
        self.canvas = nil
    end
    self.data = nil
    self.isDisposed = true
end

-- How many pixels one of the stage is, in the window as it is or as it can be: it can grow after
-- the picture was made.
function windowDensity()
    local stage = Player.stage
    local width, height = love.window.getDesktopDimensions()
    local spare = math.min(width / stage.stageWidth, height / stage.stageHeight, MAX_SPARE)
    return math.max(1, spare, (stage:fit()))
end

function paint(pixels, fn, context, density)
    love.graphics.push("all")
    love.graphics.reset()
    love.graphics.setCanvas({ pixels.canvas, stencil = true })
    Backdrop.forgetFramebuffer(pixels.canvas)
    fn(context, density)
    love.graphics.flushBatch()
    leaveTarget()
end

-- What the canvas starts with.
function fillAll(pixels)
    local r, g, b, a = colorOf(pixels.color, pixels.isTransparent)
    love.graphics.clear(r * a, g * a, b * a, a, true)
end

-- The picture of a file, whose colors are not premultiplied.
function drawImage(image)
    love.graphics.setBlendMode("replace", "alphamultiply")
    love.graphics.draw(image)
end

-- Starts drawing over the pixels of `canvas`, whatever was being drawn, until leaveTarget.
function setTarget(canvas)
    love.graphics.push("all")
    love.graphics.reset()
    love.graphics.setBlendMode("replace", "premultiplied")
    love.graphics.setCanvas(canvas)
end

-- The canvas is left before the pop: the samples are resolved then, and the pop would set a scissor
-- before that, which would cut what is resolved.
function leaveTarget()
    love.graphics.setCanvas()
    love.graphics.pop()
end

-- 0xAARRGGBB -> red, green, blue and alpha from 0 to 1, alpha always 1 without `hasAlpha`.
function colorOf(code, hasAlpha)
    code = (code or 0) % 2 ^ 32
    local a = hasAlpha and math.floor(code / 2 ^ 24) / 255 or 1
    local r, g, b = Color.fromHex(code)
    return r, g, b, a
end

-- A premultiplied color -> 0xAARRGGBB.
function codeOf(r, g, b, a)
    if a <= 0 then
        return 0
    end
    local red = math.floor(math.min(1, r / a) * 255 + 0.5)
    local green = math.floor(math.min(1, g / a) * 255 + 0.5)
    local blue = math.floor(math.min(1, b / a) * 255 + 0.5)
    return math.floor(a * 255 + 0.5) * 2 ^ 24 + red * 65536 + green * 256 + blue
end

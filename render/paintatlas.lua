-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The pictures of the paints (gradients and bitmaps) in the layers of one texture array, so the
-- whole scene is drawn with the same texture. What each paint is and where it is goes in a
-- PaintTable. Colors are premultiplied: filtering them does not give dark edges.
-- A layer takes 16 MB, and a typical scene fits in one or two.
PaintAtlas = Object:extend()

local PAGE = 2048 -- texels, each side of a layer
local RAMP_WIDTH = 256 -- texels of a gradient
local RAMP_HEIGHT = 3 -- the middle row is the one read, the others keep the neighbors away
local BORDER = 1 -- texels around a bitmap

local GRADIENT_KIND = { linear = PaintTable.LINEAR, radial = PaintTable.RADIAL }

local newRamp, colorAt, beginLayer, addBitmap, drawWithBorder, allocate, grow

function PaintAtlas:new()
    self.texture = nil
    self.layers = 0
    self.packers = {} -- layer -> its ShelfPacker
    self.paintTable = PaintTable()
    self.known = {} -- key of a gradient or bitmap -> its paint
    grow(self)
end

-- The paint of a gradient. `kind` and `stops` as the Tessellator gives them.
function PaintAtlas:gradient(kind, stops)
    local key = kind .. ":" .. table.concat(stops, ",")
    local known = self.known[key]
    if known then
        return known
    end

    -- draw it on the atlas
    local ramp = newRamp(stops)
    local layer, x, y = allocate(self, RAMP_WIDTH, RAMP_HEIGHT)
    beginLayer(self.texture, layer, "premultiplied")
    love.graphics.draw(ramp, x, y)
    love.graphics.pop()
    love.graphics.flushBatch() -- before the image goes away
    ramp:release()

    -- from the middle of the first texel to the middle of the last, on the middle row
    local u0, v0 = (x + 0.5) / PAGE, (y + 1.5) / PAGE
    local du = (RAMP_WIDTH - 1) / PAGE
    local paint = self.paintTable:add(GRADIENT_KIND[kind], layer, 1, 1, u0, v0, du, 0)
    self.known[key] = paint
    return paint
end

-- The paint of the bitmap `id` of `file`; one that draws nothing when it can not be read.
function PaintAtlas:bitmap(file, id, repeating)
    -- a bitmap used both repeating and not is two paints
    local mode = repeating and "r" or "c"
    local key = ("%s:%d:%s"):format(file.key or tostring(file), id, mode)
    local known = self.known[key]
    if known then
        return known
    end

    -- read it and put it on the atlas
    local image = file:bitmap(id)
    local paint
    if image then
        paint = addBitmap(self, image, repeating)
        image:release() -- the atlas has its own copy
    else
        paint = self.paintTable:add(PaintTable.NONE, 1, 1, 1, 0, 0, 0, 0)
    end

    self.known[key] = paint
    return paint
end

function newRamp(stops)
    local data = love.image.newImageData(RAMP_WIDTH, RAMP_HEIGHT)
    for i = 0, RAMP_WIDTH - 1 do
        local r, g, b, a = colorAt(stops, i / (RAMP_WIDTH - 1))
        for row = 0, RAMP_HEIGHT - 1 do
            data:setPixel(i, row, r * a, g * a, b * a, a)
        end
    end
    return love.graphics.newImage(data)
end

-- The color of a gradient at `t` (0 to 1). `stops` is { ratio, r, g, b, a, ratio, ... }.
function colorAt(stops, t)
    if t <= stops[1] then
        return stops[2], stops[3], stops[4], stops[5]
    end

    -- between two stops
    for k = 5, #stops - 5, 5 do
        local ratio = stops[k + 1]
        if t <= ratio then
            local p = k - 5 -- the stop before
            local from = stops[p + 1]
            local f = 0
            if ratio > from then
                f = (t - from) / (ratio - from)
            end
            return stops[p + 2] + (stops[k + 2] - stops[p + 2]) * f,
                   stops[p + 3] + (stops[k + 3] - stops[p + 3]) * f,
                   stops[p + 4] + (stops[k + 4] - stops[p + 4]) * f,
                   stops[p + 5] + (stops[k + 5] - stops[p + 5]) * f
        end
    end

    -- after the last
    local last = #stops - 5
    return stops[last + 2], stops[last + 3], stops[last + 4], stops[last + 5]
end

-- Starts drawing over the pixels of a layer, whatever state was set. End with love.graphics.pop().
function beginLayer(texture, layer, alphaMode)
    love.graphics.push("all")
    love.graphics.setCanvas({ { texture, layer = layer } })
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setBlendMode("replace", alphaMode)
    love.graphics.setColor(1, 1, 1, 1)
end

function addBitmap(atlas, image, repeating)
    -- shrink what is bigger than a layer
    local w, h = image:getDimensions()
    local room = PAGE - 2 * BORDER
    local fit = math.min(1, room / w, room / h)
    local drawnW = math.max(1, math.floor(w * fit))
    local drawnH = math.max(1, math.floor(h * fit))

    local layer, x, y = allocate(atlas, drawnW + 2 * BORDER, drawnH + 2 * BORDER)
    beginLayer(atlas.texture, layer, "alphamultiply")
    drawWithBorder(image, x + BORDER, y + BORDER, drawnW / w, drawnH / h)
    love.graphics.pop()
    love.graphics.flushBatch() -- before the caller releases the image

    -- from the middle of the first texel to the middle of the last
    local kind = repeating and PaintTable.REPEATING or PaintTable.BITMAP
    local u0, v0 = (x + BORDER + 0.5) / PAGE, (y + BORDER + 0.5) / PAGE
    local du, dv = (drawnW - 1) / PAGE, (drawnH - 1) / PAGE
    return atlas.paintTable:add(kind, layer, w, h, u0, v0, du, dv)
end

-- The border repeats the pixels of the edge, so filtering there does not reach a neighbor: the
-- image is drawn once moved to each side and then in its place.
function drawWithBorder(image, x, y, scaleX, scaleY)
    love.graphics.draw(image, x - BORDER, y, 0, scaleX, scaleY)
    love.graphics.draw(image, x + BORDER, y, 0, scaleX, scaleY)
    love.graphics.draw(image, x, y - BORDER, 0, scaleX, scaleY)
    love.graphics.draw(image, x, y + BORDER, 0, scaleX, scaleY)
    love.graphics.draw(image, x, y, 0, scaleX, scaleY)
end

-- A free spot of w by h texels: its layer (from 1) and its corner.
function allocate(atlas, w, h)
    for layer = 1, atlas.layers do
        local x, y = atlas.packers[layer]:place(w, h)
        if x then
            return layer, x, y
        end
    end

    -- all full
    grow(atlas)
    local x, y = atlas.packers[atlas.layers]:place(w, h)
    return atlas.layers, x, y
end

-- Adds a layer. The depth of a texture can not change: the layers are copied to a new one.
function grow(atlas)
    local layers = atlas.layers + 1
    local options = { type = "array", dpiscale = 1 }
    local texture = love.graphics.newCanvas(PAGE, PAGE, layers, options)
    texture:setFilter("linear", "linear")

    -- copy the old layers, and leave the new one clear
    for layer = 1, layers do
        beginLayer(texture, layer, "premultiplied")
        love.graphics.clear(0, 0, 0, 0)
        if layer <= atlas.layers then
            love.graphics.drawLayer(atlas.texture, layer, 0, 0)
        end
        love.graphics.pop()
    end

    -- take the place of the old texture
    if atlas.texture then
        atlas.texture:release()
    end
    atlas.texture = texture
    atlas.layers = layers
    atlas.packers[layers] = ShelfPacker(PAGE)
end

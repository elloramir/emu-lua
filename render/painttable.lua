-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The list of paints the shader reads, in a texture. The `paint` of a vertex is a place in it.
-- Two texels a paint:
--   0   kind, layer of the atlas (from 0), width and height (a bitmap: the pixels its u, v are in)
--   1   the rectangle on the layer, from 0 to 1: u0, v0, du, dv
-- Paint 0 is always there: the color of the vertex.
PaintTable = Object:extend()

-- The kinds, that render/shader.lua has too.
PaintTable.SOLID     = 0
PaintTable.LINEAR    = 1
PaintTable.RADIAL    = 2
PaintTable.BITMAP    = 3
PaintTable.REPEATING = 4 -- a bitmap that repeats
PaintTable.NONE      = 5 -- draws nothing

local TEXELS = 2
local FLOATS = TEXELS * 4

function PaintTable:new()
    self.image = FloatImage()
    self.texture = nil
    self.count = 0
    self.isDirty = false
    self:add(PaintTable.SOLID, 1, 1, 1, 0, 0, 0, 0)
end

-- `layer` counts from 1, as LÖVE does. Returns the number of the paint.
function PaintTable:add(kind, layer, w, h, u0, v0, du, dv)
    local paint = self.count
    self.count = paint + 1
    local hasGrown = self.image:reserve(self.count * TEXELS)
    if hasGrown then
        self.texture = self.image:newTexture()
    end

    local f = self.image.floats + paint * FLOATS
    f[0], f[1], f[2], f[3] = kind, layer - 1, w, h
    f[4], f[5], f[6], f[7] = u0, v0, du, dv
    self.isDirty = true
    return paint
end

-- Sends the new paints to the GPU. Before drawing.
function PaintTable:flush()
    if self.isDirty then
        self.texture:replacePixels(self.image.data)
        self.isDirty = false
    end
end

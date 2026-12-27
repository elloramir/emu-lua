-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What the shader knows of each shape of a Batch: in a texture, or in a uniform for a batch of a
-- few shapes. To change a texture between two draws makes the driver wait, and most of the batches
-- that change all the time are small. Nine texels an instance:
--   0      matrix before: a, b, c, d
--   1      move: tx, ty before, tx, ty now
--   2      matrix now: a, b, c, d
--   3..6   color matrix (see math/color.lua), a row each, without the offsets
--   7      its offsets
--   8      flags: is added (blend "add"), has a color matrix
InstanceBuffer = Object:extend()

local TEXELS = 9 -- INSTANCE_TEXELS of render/shader.lua
local FLOATS = TEXELS * 4

-- The most that go in the uniform: an OpenGL 3 card may have no room for more than 256 vectors.
InstanceBuffer.FEW = 24

-- With the last number (the flag) at 0 the shader does not read the rest.
local NO_COLOR = {
    1, 0, 0, 0, 0,
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, 1, 0,
    0,
}

function InstanceBuffer:new()
    self.image = FloatImage()
    -- two, written in turns: never the one the last draw used. Made when first written: most
    -- batches are written once
    self.textures = {}
    self.turn = 1
    self.texture = nil -- the one to draw with
    self.isDirty = false
    self.count = 0 -- instances in it
    self:reserve(1)
end

function InstanceBuffer:reserve(count)
    self.count = count
    local hasGrown = self.image:reserve(count * TEXELS)
    if hasGrown then
        self.textures = {} -- the old ones are too small
        self.texture = nil
    end
end

-- Writes the instance `index` (from 0). `m` is a C array with, from `q` on, the matrix before and
-- the matrix now (a, b, c, d, tx, ty each). `color` can be nil. `added` is 1 for the blend "add",
-- or 0.
function InstanceBuffer:writeAt(index, m, q, color, added)
    local f = self.image.floats + index * FLOATS
    color = color or NO_COLOR

    f[0], f[1], f[2], f[3] = m[q], m[q + 1], m[q + 2], m[q + 3]
    f[4], f[5], f[6], f[7] = m[q + 4], m[q + 5], m[q + 10], m[q + 11]
    f[8], f[9], f[10], f[11] = m[q + 6], m[q + 7], m[q + 8], m[q + 9]

    f[12], f[13], f[14], f[15] = color[1], color[2], color[3], color[4]
    f[16], f[17], f[18], f[19] = color[6], color[7], color[8], color[9]
    f[20], f[21], f[22], f[23] = color[11], color[12], color[13], color[14]
    f[24], f[25], f[26], f[27] = color[16], color[17], color[18], color[19]
    f[28], f[29], f[30], f[31] = color[5], color[10], color[15], color[20]

    f[32], f[33] = added, color[21]
    self.isDirty = true
end

-- Sends what was written to the GPU. The few wait for `bind`.
function InstanceBuffer:upload()
    if self.count <= InstanceBuffer.FEW then
        return
    end
    -- a batch with nothing but other batches has no instance, and the shader still wants a texture
    if not self.isDirty and self.texture then
        return
    end
    self.isDirty = false
    self.turn = 3 - self.turn
    local texture = self.textures[self.turn]
    if texture then
        self.image:write(texture, self.count * TEXELS)
    else
        texture = self.image:newTexture()
        self.textures[self.turn] = texture
    end
    self.texture = texture
end

-- Gives the instances to `program`, for the next draws.
function InstanceBuffer:bind(program)
    local isFew = self.count <= InstanceBuffer.FEW
    program:set("isFew", isFew and 1 or 0)
    if isFew then
        program:setMany("fewInstances", self.image.floats, self.count * TEXELS)
    else
        program:setTexture("instances", self.texture)
    end
end

function InstanceBuffer:release()
    for _, texture in pairs(self.textures) do
        texture:release()
    end
    self.textures = {}
    self.texture = nil
end

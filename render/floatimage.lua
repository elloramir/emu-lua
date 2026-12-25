-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A growing array of floats that the shader reads as a texture, four to a texel: it is how tables
-- of numbers (InstanceBuffer, PaintTable) reach the GPU. `floats` is a C array over the pixels.
-- Texel i is in the column i % WIDTH of the row floor(i / WIDTH), as `fetchTexel` of
-- render/shader.lua counts them.
FloatImage = Object:extend()

FloatImage.WIDTH = 1024 -- texels

function FloatImage:new()
    self.rows = 0
    self.data = nil
    self.floats = nil
end

-- Makes room for `texels`, keeping what is there. True when it grew: `floats` is another array, and
-- the textures made before are too small.
function FloatImage:reserve(texels)
    local rows = math.ceil(texels / FloatImage.WIDTH)
    if rows <= self.rows then
        return false
    end

    -- at least double, so adding one by one does not copy it every time
    rows = math.max(rows, self.rows * 2)
    local data = love.image.newImageData(FloatImage.WIDTH, rows, "rgba32f")
    if self.data then
        ffi.copy(data:getFFIPointer(), self.data:getFFIPointer(), self.data:getSize())
    end
    self.data = data
    self.rows = rows
    self.floats = ffi.cast("float*", data:getFFIPointer())
    return true
end

-- A texture with what is there now. Send later changes with texture:replacePixels(image.data).
function FloatImage:newTexture()
    local texture = love.graphics.newImage(self.data)
    texture:setFilter("nearest", "nearest")
    return texture
end

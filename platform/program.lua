-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A shader: the code of the card, in GLSL 3.30, and the values it is given. What the code finds
-- already declared is in native/emu_gpu.c (VERTEX_HEAD, PIXEL_HEAD and PICTURE_HEAD).
--
--   local program = Program({
--       pixel = "uniform float amount; void main() { outColor = ... }",
--       uniforms = { { "amount", 1 } },
--       textures = { { "mask" } },
--   })
--   program:set("amount", 0.5)
Program = Object:extend()

local VERTEX, PIXEL = ("v"):byte(), ("p"):byte()
local PLAIN, ARRAY = ("2"):byte(), ("a"):byte()

local uniformListOf, textureListOf

-- `parts`:
--   pixel      the code
--   vertex     the code of the vertices, nil for one that draws textures
--   uniforms   { name, width, count, group, isVertex }: `count` values (1 when nil) of `width`
--              floats: 1, 2, 4 or 16. The ones of a group, a number from 1 to 7 (1 when nil), come
--              one after the other, are all of the same stage, and are sent together
--   textures   { name, isArray, isVertex }
function Program:new(parts)
    local uniforms, textures = parts.uniforms or {}, parts.textures or {}
    self.handle = Native.emu_shader_new(parts.vertex, parts.pixel,
        uniformListOf(uniforms), #uniforms, textureListOf(textures), #textures)
    if self.handle == nil then
        error(ffi.string(Native.emu_error()), 3)
    end

    self.values, self.groups = {}, {} -- name -> where its floats are, and its group
    for i, uniform in ipairs(uniforms) do
        self.values[uniform[1]] = Native.emu_shader_values(self.handle, i - 1)
        self.groups[uniform[1]] = uniform[4] or 1
    end
    self.slots, self.held = {}, {} -- name of a texture -> its number, and the one it has
    for i, texture in ipairs(textures) do
        self.slots[texture[1]] = i - 1
    end
end

-- Up to four floats of a uniform.
function Program:set(name, a, b, c, d)
    local values = self.values[name]
    values[0] = a
    if b then
        values[1] = b
    end
    if c then
        values[2], values[3] = c, d
    end
    Native.emu_shader_changed(self.handle, self.groups[name], 0)
end

-- The first `count` values, of four floats (16 bytes) each, of the only uniform of a group.
function Program:setMany(name, floats, count)
    ffi.copy(self.values[name], floats, count * 16)
    Native.emu_shader_changed(self.handle, self.groups[name], count)
end

function Program:setTexture(name, texture)
    self.held[name] = texture -- it can not go away while it is here
    Native.emu_shader_set_texture(self.handle, self.slots[name], texture and texture.handle)
end

-- The two lists as arrays of C.
function uniformListOf(uniforms)
    local list = ffi.new("emu_uniform[?]", #uniforms)
    for i, uniform in ipairs(uniforms) do
        local name, width, count, group, isVertex = unpack(uniform, 1, 5)
        local entry = list[i - 1]
        entry.name = name
        entry.width = width
        entry.count = count or 1
        entry.group = group or 1
        entry.stage = isVertex and VERTEX or PIXEL
    end
    return list
end

function textureListOf(textures)
    local list = ffi.new("emu_sampler[?]", #textures)
    for i, texture in ipairs(textures) do
        local name, isArray, isVertex = unpack(texture, 1, 3)
        local entry = list[i - 1]
        entry.name = name
        entry.kind = isArray and ARRAY or PLAIN
        entry.stage = isVertex and VERTEX or PIXEL
    end
    return list
end

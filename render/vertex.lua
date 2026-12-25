-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The one vertex every triangle is made of, 28 bytes:
--   x, y         place in the space of the shape (the matrix of the instance takes it to the stage)
--   u, v         place in the paint: -1 to 1 for a gradient, pixels for a bitmap. With a color
--                (paint 0): from x, y to the side of a stroke, zero for a fill
--   inst         instance it belongs to, counted from the first of its block (see mesh.lua and
--                instancebuffer.lua)
--   paint        paint that fills it (see render/painttable.lua); 0 is its own color
--   r, g, b, a   that color, straight alpha (white for gradients and bitmaps)
--
-- GeometryBuilder writes it in a worker, GeometryCache sets `paint` and Mesh sets `inst`.
--
-- The triangles are three indices each, uint32, from 0: places in the list of vertices.
Vertex = {}

-- The type can only be declared once in each Lua state.
if not pcall(ffi.typeof, "SceneVertex") then
    ffi.cdef([[
        typedef struct {
            float x, y;
            float u, v;
            float inst, paint;
            uint8_t r, g, b, a;
        } SceneVertex;
    ]])
end

local POINTER = ffi.typeof("SceneVertex*")
local INDEX_POINTER = ffi.typeof("uint32_t*")

-- bytes
Vertex.SIZE = ffi.sizeof("SceneVertex")
Vertex.INDEX_SIZE = ffi.sizeof("uint32_t")

-- The same fields for love.graphics.newMesh, with the names the shader gives them.
Vertex.FORMAT = {
    { "VertexPosition", "float", 2 },
    { "aPaintCoord",    "float", 2 },
    { "aRef",           "float", 2 },
    { "VertexColor",    "byte",  4 },
}

-- The vertices of `data` (a love Data) as a C array. It does not keep `data` alive.
function Vertex.cast(data)
    return ffi.cast(POINTER, data:getFFIPointer())
end

-- The indices of `data`, the same way.
function Vertex.castIndices(data)
    return ffi.cast(INDEX_POINTER, data:getFFIPointer())
end

-- A love Data with the indices of `list`.
function Vertex.packIndices(list)
    local data = love.data.newByteData(#list * Vertex.INDEX_SIZE)
    local indices = Vertex.castIndices(data)
    for i = 1, #list do
        indices[i - 1] = list[i]
    end
    return data
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The one vertex every triangle is made of, 24 bytes:
--   x, y         place in the space of the shape (the matrix of the instance takes it to the stage)
--   u, v         place in the paint: -1 to 1 for a gradient, pixels for a bitmap. With a color
--                (paint 0): from x, y to the side of a stroke, zero for a fill
--   inst         instance it belongs to, counted from the first of its block (see mesh.lua and
--                instancebuffer.lua)
--   paint        paint that fills it (see render/painttable.lua); 0 is its own color. The two are
--                numbers up to 65535, that the shader gets from 0 to 1
--   r, g, b, a   that color, straight alpha (white for gradients and bitmaps)
--
-- GeometryBuilder writes it in a worker, GeometryCache sets `paint` and Mesh sets `inst`.
--
-- The triangles are three indices each, from 0: places in the list of vertices. They are uint16, or
-- uint32 for a list too long for that (`isWide`).
Vertex = {}

-- The type can only be declared once in each Lua state.
if not pcall(ffi.typeof, "SceneVertex") then
    ffi.cdef([[
        typedef struct {
            float x, y;
            float u, v;
            uint16_t inst, paint;
            uint8_t r, g, b, a;
        } SceneVertex;
    ]])
end

local POINTER = ffi.typeof("SceneVertex*")
local INDEX_POINTER = ffi.typeof("uint16_t*")
local WIDE_POINTER = ffi.typeof("uint32_t*")
local MOST_NARROW = 65535 -- vertices: in some cards the last index of 16 bits means something else

-- bytes
Vertex.SIZE = ffi.sizeof("SceneVertex")

-- The same fields for love.graphics.newMesh, with the names the shader gives them.
Vertex.FORMAT = {
    { "VertexPosition", "float", 2 },
    { "aPaintCoord",    "float", 2 },
    { "aRef",           "unorm16", 2 },
    { "VertexColor",    "byte",  4 },
}

-- The vertices of `data` (a love Data) as a C array. It does not keep `data` alive.
function Vertex.cast(data)
    return ffi.cast(POINTER, data:getFFIPointer())
end

-- Whether the indices of a list of so many vertices are uint32.
function Vertex.isWide(vertexCount)
    return vertexCount > MOST_NARROW
end

-- bytes of an index
function Vertex.indexSize(isWide)
    return isWide and 4 or 2
end

-- A love Data for the triangles of a shape: `count` vertices, and after them the indices, which are
-- those of `list`.
function Vertex.newData(count, list)
    local bytes = #list * Vertex.indexSize(Vertex.isWide(count))
    local data = love.data.newByteData(count * Vertex.SIZE + bytes)
    local indices = Vertex.castIndices(data, count)
    for i = 1, #list do
        indices[i - 1] = list[i]
    end
    return data
end

-- The indices of one of those, as a C array.
function Vertex.castIndices(data, count)
    local bytes = ffi.cast("char*", data:getFFIPointer()) + count * Vertex.SIZE
    return ffi.cast(Vertex.isWide(count) and WIDE_POINTER or INDEX_POINTER, bytes)
end

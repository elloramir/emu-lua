-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Triangles in the memory of the card: vertices, and three indices for each. The layout of a vertex
-- is the one of render/vertex.lua, and Draw.mesh draws them.
MeshBuffer = Object:extend()

function MeshBuffer:new(vertexCount, vertexSize)
    self.handle = ffi.gc(Native.emu_mesh_new(vertexCount, vertexSize), Native.emu_mesh_free)
end

-- `size` and `offset` are bytes. To write from the start forgets all that was there.
function MeshBuffer:writeVertices(vertices, size, offset)
    Native.emu_mesh_write(self.handle, vertices, size, offset)
end

-- All of the indices, uint32 when `isWide` and uint16 when not.
function MeshBuffer:writeIndices(indices, size, isWide)
    Native.emu_mesh_write_indices(self.handle, indices, size, isWide and 1 or 0)
end

function MeshBuffer:release()
    if self.handle then
        Native.emu_mesh_free(ffi.gc(self.handle, nil))
        self.handle = nil
    end
end

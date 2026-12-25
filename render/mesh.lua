-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A block of the triangles of a Batch: vertices and indices are gathered in memory that grows as
-- needed, then uploaded to a LÖVE Mesh (`drawable`, nil while there was nothing to upload).
--
-- A block is filled again from the start each time its batch is compiled. Copying and uploading are
-- what costs, and most compiles only move things (that is in the instances, not here), so it keeps
-- the list of what it has: while the same geometries come in the same order, nothing is done.
Mesh = Object:extend()

local MIN_VERTICES = 1024
local MIN_INDICES  = 4096

-- Memory given up by blocks that grew or were released, for the next to take: a new one is cleared
-- by the system, which is what costs when many batches are compiled at once.
local POOL_LIMIT = 32 * 1024 * 1024 -- bytes kept
local pool = {} -- bytes -> list of ByteData
local pooled = 0 -- bytes in it

local grow, take, give

function Mesh:new()
    self.vertexData = nil -- the memory `vertices` points to
    self.vertices = nil
    self.vertexCount = 0
    self.vertexCapacity = 0

    self.indexData = nil -- the memory `indices` points to
    self.indices = nil
    self.indexCount = 0
    self.indexCapacity = 0

    self.drawable = nil
    self.drawableCapacity = 0 -- vertices

    self.geometries = {} -- what it was filled with, in order
    self.geometryCount = 0
    self.changedFrom = nil -- first vertex that differs from what was uploaded, nil for none
    self.head = nil -- the display object that opens the block, see BatchCompiler
    self.firstInstance = 0 -- instance of the batch that is instance 0 in the block
end

-- Starts to fill the block again; what it had stays, to be compared with.
function Mesh:reset()
    self.vertexCount = 0
    self.indexCount = 0
    self.geometryCount = 0
    self.changedFrom = nil
end

function Mesh:reserve(vertices, indices)
    if vertices > self.vertexCapacity then
        self.vertexData, self.vertexCapacity = grow(self.vertexData, self.vertexCount,
            self.vertexCapacity, vertices, MIN_VERTICES, Vertex.SIZE)
        self.vertices = Vertex.cast(self.vertexData)
    end
    if indices > self.indexCapacity then
        self.indexData, self.indexCapacity = grow(self.indexData, self.indexCount,
            self.indexCapacity, indices, MIN_INDICES, Vertex.INDEX_SIZE)
        self.indices = Vertex.castIndices(self.indexData)
    end
end

-- Adds `geometry` (see GeometryCache). Its instance, inside the block, is its place in the list.
function Mesh:add(geometry)
    local count, indexCount = geometry.count, geometry.indexCount
    local vertexBase, indexBase = self.vertexCount, self.indexCount
    local instance = self.geometryCount
    self.geometryCount = instance + 1
    self.vertexCount = vertexBase + count
    self.indexCount = indexBase + indexCount

    -- same as last time, and so is everything before it -> it is already there
    if not self.changedFrom and self.geometries[self.geometryCount] == geometry then
        return
    end
    self.changedFrom = self.changedFrom or vertexBase
    self.geometries[self.geometryCount] = geometry
    self:reserve(self.vertexCount, self.indexCount)

    -- the vertices, now of this instance
    local vertices = self.vertices
    ffi.copy(vertices + vertexBase, geometry.vertices, count * Vertex.SIZE)
    for i = 0, count - 1 do
        vertices[vertexBase + i].inst = instance
    end

    -- the indices of the geometry count from its own first vertex
    local indices, source = self.indices, geometry.indices
    for i = 0, indexCount - 1 do
        indices[indexBase + i] = source[i] + vertexBase
    end
end

-- Sends what changed since the last upload. Triangles left over from a longer block stay on the
-- GPU: the commands never draw past `indexCount`.
function Mesh:upload()
    -- what is past the end is forgotten: it is not there to be compared with any more
    for i = #self.geometries, self.geometryCount + 1, -1 do
        self.geometries[i] = nil
    end
    local from = self.changedFrom
    if not from or self.indexCount == 0 then
        return
    end

    -- a LÖVE Mesh can not grow
    if not self.drawable or self.drawableCapacity ~= self.vertexCapacity then
        if self.drawable then
            self.drawable:release()
        end
        self.drawable = love.graphics.newMesh(
            Vertex.FORMAT, self.vertexCapacity, "triangles", "dynamic")
        self.drawableCapacity = self.vertexCapacity
        from = 0 -- a new one has nothing
    end

    -- the vertices from the first that changed on; the vertex map can only be set whole
    if self.vertexCount > from then
        local bytes = (self.vertexCount - from) * Vertex.SIZE
        local view = love.data.newDataView(self.vertexData, from * Vertex.SIZE, bytes)
        self.drawable:setVertices(view, from + 1)
    end
    local indexBytes = self.indexCount * Vertex.INDEX_SIZE
    self.drawable:setVertexMap(love.data.newDataView(self.indexData, 0, indexBytes), "uint32")
end

function Mesh:release()
    if self.drawable then
        self.drawable:release()
        self.drawable = nil
    end
    self.drawableCapacity = 0
    give(self.vertexData)
    give(self.indexData)
    self.vertexData, self.vertices, self.vertexCapacity = nil, nil, 0
    self.indexData, self.indices, self.indexCapacity = nil, nil, 0
    self.geometries = {}
    self.head = nil
    self:reset()
end

-- New memory for at least `needed` items of `size` bytes, with a copy of the `count` that `data`
-- (nil the first time) holds. Returns it and its capacity, which doubles so adding is cheap.
function grow(data, count, capacity, needed, minimum, size)
    capacity = math.max(minimum, capacity * 2)
    while capacity < needed do
        capacity = capacity * 2
    end

    local grown = take(capacity * size)
    if data then
        -- `count` can be that of what is about to be written: the old memory ends before it
        local held = math.min(count, data:getSize() / size)
        ffi.copy(grown:getFFIPointer(), data:getFFIPointer(), held * size)
        give(data)
    end
    return grown, capacity
end

-- Memory of `bytes`, with anything in it.
function take(bytes)
    local list = pool[bytes]
    local data = list and table.remove(list)
    if data then
        pooled = pooled - bytes
        return data
    end
    return love.data.newByteData(bytes)
end

-- Keeps memory that nothing reads any more. `data` can be nil.
function give(data)
    local bytes = data and data:getSize()
    if not bytes then
        return
    end
    if pooled + bytes > POOL_LIMIT then
        data:release() -- the collector does not count its size, and can leave it for long
        return
    end
    local list = pool[bytes] or {}
    pool[bytes] = list
    list[#list + 1] = data
    pooled = pooled + bytes
end

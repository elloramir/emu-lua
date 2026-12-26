-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A block of the triangles of a Batch, in a LÖVE Mesh (`drawable`, nil while there was nothing to
-- upload). What is kept here is the list of the geometries in it: the triangles are put together in
-- memory that all the blocks share, only to be uploaded.
--
-- A block is filled again from the start each time its batch is compiled. Uploading is what costs,
-- and most compiles only move things (that is in the instances, not here): while the same
-- geometries come in the same order, nothing is done.
Mesh = Object:extend()

local MIN_CAPACITY = 64 -- vertices
local SLACK = 1.25 -- how much more than it needs a block gets when it grows
local TOO_BIG = 4 -- one with so many times what it needs is made again
local MIN_SCRATCH = 256 * 1024 -- bytes
local MAX_SCRATCH = 4 * 1024 * 1024 -- one that had to be bigger is not kept

-- Where the triangles are put together: { data, bytes }.
local vertexScratch, indexScratch = {}, {}

local makeDrawable, uploadVertices, uploadIndices, reserve, trim

function Mesh:new()
    self.vertexCount = 0
    self.indexCount = 0
    self.drawable = nil
    self.capacity = 0 -- vertices of the drawable

    self.geometries = {} -- what it was filled with, in order
    self.geometryCount = 0
    -- the first vertex, and the first geometry, that are not what was uploaded; nil for none
    self.changedFrom = nil
    self.changedGeometry = nil
    self.head = nil -- the display object that opens the block, see BatchCompiler
    self.firstInstance = 0 -- instance of the batch that is instance 0 in the block
end

-- Starts to fill the block again; what it had stays, to be compared with.
function Mesh:reset()
    self.vertexCount = 0
    self.indexCount = 0
    self.geometryCount = 0
    self.changedFrom = nil
    self.changedGeometry = nil
end

-- Adds `geometry` (see GeometryCache). Its instance, inside the block, is its place in the list.
function Mesh:add(geometry)
    local index = self.geometryCount + 1
    self.geometryCount = index

    -- same as last time, and so is everything before it -> it is already there
    if self.changedFrom or self.geometries[index] ~= geometry then
        self.changedFrom = self.changedFrom or self.vertexCount
        self.changedGeometry = self.changedGeometry or index
        self.geometries[index] = geometry
    end
    self.vertexCount = self.vertexCount + geometry.count
    self.indexCount = self.indexCount + geometry.indexCount
end

-- Sends what changed since the last upload. Triangles left over from a longer block stay on the
-- GPU: the commands never draw past `indexCount`.
function Mesh:upload()
    -- what is past the end is forgotten: it is not there to be compared with any more
    for i = #self.geometries, self.geometryCount + 1, -1 do
        self.geometries[i] = nil
    end
    if not self.changedFrom or self.indexCount == 0 then
        return
    end

    -- a LÖVE Mesh can not grow
    local isTooBig = self.capacity > MIN_CAPACITY and self.capacity > self.vertexCount * TOO_BIG
    if self.vertexCount > self.capacity or isTooBig then
        makeDrawable(self)
    end
    uploadVertices(self)
    uploadIndices(self)
    self.changedFrom, self.changedGeometry = nil, nil
end

function Mesh:release()
    if self.drawable then
        self.drawable:release()
        self.drawable = nil
    end
    self.capacity = 0
    self.geometries = {}
    self.head = nil
    self:reset()
end

-- A new drawable, that has nothing yet.
function makeDrawable(mesh)
    if mesh.drawable then
        mesh.drawable:release()
    end
    mesh.capacity = math.max(MIN_CAPACITY, math.ceil(mesh.vertexCount * SLACK))
    mesh.drawable = love.graphics.newMesh(Vertex.FORMAT, mesh.capacity, "triangles", "dynamic")
    mesh.changedFrom, mesh.changedGeometry = 0, 1
end

-- The vertices from the first that changed on, now of the instances of this block.
function uploadVertices(mesh)
    local from = mesh.changedFrom
    local bytes = (mesh.vertexCount - from) * Vertex.SIZE
    if bytes == 0 then
        return
    end

    local vertices = Vertex.cast(reserve(vertexScratch, bytes))
    local base = 0
    for i = mesh.changedGeometry, mesh.geometryCount do
        local geometry = mesh.geometries[i]
        local count = geometry.count
        ffi.copy(vertices + base, (geometry:open()), count * Vertex.SIZE)
        for k = base, base + count - 1 do
            vertices[k].inst = i - 1
        end
        base = base + count
    end
    mesh.drawable:setVertices(love.data.newDataView(vertexScratch.data, 0, bytes), from + 1)
    trim(vertexScratch)
end

-- All of them: the map of a LÖVE Mesh can only be set whole. Those of a geometry count from its own
-- first vertex.
function uploadIndices(mesh)
    local isWide = Vertex.isWide(mesh.vertexCount)
    local bytes = mesh.indexCount * Vertex.indexSize(isWide)
    local indices = ffi.cast(isWide and "uint32_t*" or "uint16_t*",
        reserve(indexScratch, bytes):getFFIPointer())
    local base, vertexBase = 0, 0
    for i = 1, mesh.geometryCount do
        local geometry = mesh.geometries[i]
        local _, source = geometry:open()
        for k = 0, geometry.indexCount - 1 do
            indices[base + k] = source[k] + vertexBase
        end
        base = base + geometry.indexCount
        vertexBase = vertexBase + geometry.count
    end
    local view = love.data.newDataView(indexScratch.data, 0, bytes)
    mesh.drawable:setVertexMap(view, isWide and "uint32" or "uint16")
    trim(indexScratch)
end

-- Memory of at least `bytes`, with anything in it.
function reserve(scratch, bytes)
    if not scratch.data or scratch.bytes < bytes then
        if scratch.data then
            scratch.data:release()
        end
        scratch.bytes = math.max(MIN_SCRATCH, bytes)
        scratch.data = love.data.newByteData(scratch.bytes)
    end
    return scratch.data
end

function trim(scratch)
    if scratch.bytes > MAX_SCRATCH then
        scratch.data:release()
        scratch.data, scratch.bytes = nil, nil
    end
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The triangles of a shape. They are only read to be uploaded (render/mesh.lua), so what is kept of
-- them is compressed: `open` gives them, and they are let go of when nobody asked for a second.
--   count, indexCount   vertices and indices: see render/vertex.lua
--   usedAt              the last turn it was opened, see Geometry.nextTurn
Geometry = Object:extend()

-- For what is made here, that the main thread compresses. The workers have a better one, that
-- takes them longer: see render/geometrybuilder.lua.
local QUICK_FORMAT = "lz4"
local FORMAT = "zlib" -- the one of the workers

local turn = 0
local opened = {} -- the ones that have their triangles at hand

local unpacked, close, setPaints

-- `packed` is a Block, compressed, with the vertices and then the indices, and `data` the same as
-- it was: one of the two can be nil. `paints`, when it is not nil, is the number that the paints of
-- the vertices have in the atlas: { [0] = 0, 12, 40 }.
function Geometry:new(count, indexCount, packed, data, paints)
    self.count = count
    self.indexCount = indexCount
    self.packed = packed
    self.format = FORMAT
    self.paints = paints
    self.data = nil
    self.vertices, self.indices = nil, nil
    self.usedAt = turn
    if data then
        self:hold(data)
    end
end

-- The vertices and the indices, as C arrays. They are only good until the end of the frame.
function Geometry:open()
    self.usedAt = turn
    if not self.data then
        self:hold(unpacked(self))
    end
    return self.vertices, self.indices
end

function Geometry:hold(data)
    self.data = data
    self.vertices = Vertex.cast(data)
    self.indices = Vertex.castIndices(data, self.count)
    opened[#opened + 1] = self
    if self.paints then
        setPaints(self)
    end
end

-- To call about once a second: closes the ones that were not read since the last time.
function Geometry.nextTurn()
    local kept = 0
    for i = 1, #opened do
        local geometry = opened[i]
        opened[i] = nil
        if geometry.usedAt == turn then
            kept = kept + 1
            opened[kept] = geometry
        else
            close(geometry)
        end
    end
    turn = turn + 1
end

function unpacked(geometry)
    local size = Vertex.dataSize(geometry.count, geometry.indexCount)
    return Bytes.decompress(geometry.format, geometry.packed, size)
end

function close(geometry)
    if not geometry.packed then
        geometry.packed = Bytes.compress(QUICK_FORMAT, geometry.data)
        geometry.format = QUICK_FORMAT
        geometry.paints = nil -- the ones of the atlas are written in it
    end
    geometry.data:release()
    geometry.data, geometry.vertices, geometry.indices = nil, nil, nil
end

function setPaints(geometry)
    local vertices, paints = geometry.vertices, geometry.paints
    for i = 0, geometry.count - 1 do
        vertices[i].paint = paints[vertices[i].paint]
    end
end

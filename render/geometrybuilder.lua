-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- From the bytes of a shape tag to the vertex and index buffers of its triangles. Runs in the
-- worker threads; GeometryCache asks for it and gets the answer.
GeometryBuilder = {}

local parse, packVertices

-- `task` is what File:shapeTag gives: the `bytes` of the tag, its `type`, the ratio of a `morph`
-- and the `fonts` of a text. The answer goes through a channel, so the triangles are love Data:
--   data, count           vertices (see render/vertex.lua), nil when the shape draws nothing
--   indices, indexCount   uint32, from 0
--   paints                what the `paint` of the vertices refers to (see Tessellator)
function GeometryBuilder.build(task)
    return GeometryBuilder.pack(Tessellator.shape(parse(task)))
end

-- The same answer from what the Tessellator made.
function GeometryBuilder.pack(triangles)
    local answer = {
        count = triangles.count,
        indexCount = #triangles.indices,
        paints = triangles.paints,
    }
    if triangles.count > 0 and #triangles.indices > 0 then
        answer.data = packVertices(triangles)
        answer.indices = Vertex.packIndices(triangles.indices)
    end
    return answer
end

function parse(task)
    if task.fonts then
        return SwfText.parse(task.bytes, task.type, task.fonts)
    end
    if task.morph then
        return SwfMorph.at(SwfMorph.parse(task.bytes, task.type), task.morph)
    end
    return SwfShape.parse(task.bytes, task.type)
end

function packVertices(triangles)
    local data = love.data.newByteData(triangles.count * Vertex.SIZE)
    local vertices = Vertex.cast(data)
    local list = triangles.vertices
    for i = 0, triangles.count - 1 do
        local k = i * Tessellator.STRIDE
        local vertex = vertices[i]
        vertex.x, vertex.y = list[k + 1], list[k + 2]
        vertex.u, vertex.v = list[k + 3], list[k + 4]
        vertex.inst = 0
        vertex.paint = list[k + 5]

        -- 0..1 to a byte, rounded (the conversion to uint8_t truncates)
        vertex.r = list[k + 6] * 255 + 0.5
        vertex.g = list[k + 7] * 255 + 0.5
        vertex.b = list[k + 8] * 255 + 0.5
        vertex.a = list[k + 9] * 255 + 0.5
    end
    return data
end

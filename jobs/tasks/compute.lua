-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What the threads of ComputePool do: files and shapes (see jobs/worker.lua).
require("platform.pixels")
require("swf.inflate")
require("swf.reader")
require("swf.shaperecords")
require("swf.shapestyles")
require("swf.shapebuilder")
require("swf.shape")
require("swf.morph")
require("swf.font")
require("swf.text")
require("math.earcut")
require("math.rings")
require("math.tessellator")
require("render.vertex")
require("render.geometrybuilder")

-- { bytes, type, morph, fonts } -> see GeometryBuilder.build
function Tasks.shape(task)
    return GeometryBuilder.build(task)
end

-- { bytes } of a file of a picture -> { block, width, height }: those of its Pixels
function Tasks.decode(task)
    local pixels = Pixels.decode(task.bytes)
    return { block = pixels.block, width = pixels.width, height = pixels.height }
end

-- { bytes } of a SWF -> { body, key }: its uncompressed body, and a key that identifies the file
function Tasks.inflate(task)
    local body = Inflate.body(task.bytes)
    local key = Bytes.md5(task.bytes)
    return { body = body, key = key }
end

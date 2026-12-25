-- Copyright 2026 Elloramir.
-- All rights reserved.

-- What the threads of ComputePool do: files and shapes (see jobs/worker.lua).
bit = require("bit")
ffi = require("ffi")

require("libs.classic")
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

-- { bytes } of a SWF -> { body, key }: its uncompressed body, and a key that identifies the file
function Tasks.inflate(task)
    local body = Inflate.body(task.bytes)
    local key = love.data.encode("string", "hex", love.data.hash("md5", task.bytes))
    return { body = body, key = key }
end

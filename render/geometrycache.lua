-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The triangles of every SWF shape, made once by the workers (GeometryBuilder) and kept while their
-- file is alive. Asking for a shape that is not made yet starts it and gives nil: whoever drew
-- without it draws again when `version` changes.
GeometryCache = Object:extend()

local PENDING = {} -- in the place of a shape a worker is making
local WHITE = { 1, 1, 1, 1 }
local WAIT = 0.0005 -- seconds between looks at what the workers made

local requestShape, onShape, arrived, geometryOf, globalPaints, setPaints

-- `atlas` is the PaintAtlas the gradients and bitmaps of the shapes go to.
function GeometryCache:new(atlas)
    self.atlas = atlas
    -- file -> id -> geometry, false or PENDING. Weak: the shapes go away with their file
    self.byFile = setmetatable({}, { __mode = "k" })
    self.rectangles = {} -- corners -> geometry
    self.version = 0 -- goes up each time a shape is made
    self.waits = setmetatable({}, { __mode = "k" }) -- file -> { left, done }, see preload
    self.isHurried = false -- shapes are made here and now: for a picture a script waits for
end

-- The geometry of the shape `id`, nil when it is not made yet, false when it draws nothing.
function GeometryCache:get(file, id)
    local shapes = self.byFile[file]
    if not shapes then
        shapes = {}
        self.byFile[file] = shapes
    end

    local found = shapes[id]
    if found == PENDING then
        if not self.isHurried then
            return nil
        end
        found = nil -- made twice: the one of the worker takes its place later
    end
    if found == nil then
        return requestShape(self, shapes, file, id)
    end
    return found
end

-- Makes the shapes of a list of { file, id } and only then comes back, with all the workers on it:
-- for a picture a script waits for, before it asks for them one by one.
function GeometryCache:makeAll(list)
    local missing = {}
    for _, shape in ipairs(list) do
        if self:get(shape.file, shape.id) == nil then
            missing[#missing + 1] = shape
        end
    end
    for _, shape in ipairs(missing) do
        while self.byFile[shape.file][shape.id] == PENDING do
            love.timer.sleep(WAIT)
            ComputePool:deliver()
        end
    end
end

-- Makes every shape of `file`, on the workers, and then calls done().
function GeometryCache:preload(file, done)
    local wait = { left = 1, done = done }
    self.waits[file] = wait
    for id, character in pairs(file.chars) do
        local isDrawn = character.kind == "shape" or character.kind == "text"
        if isDrawn and self:get(file, id) == nil then
            wait.left = wait.left + 1
        end
    end
    arrived(self, file)
end

-- The geometry of triangles made by the Tessellator here and now, for what is of no file. They can
-- not have the paint of a bitmap, which is found by its file.
function GeometryCache:make(triangles)
    return geometryOf(self, nil, nil, GeometryBuilder.pack(triangles))
end

-- The geometry of a white rectangle, for the masks that are one. Kept by its corners: a mask that
-- does not change asks for the same one in every compile.
function GeometryCache:rectangle(x0, y0, x1, y1)
    local key = ("%.2f,%.2f,%.2f,%.2f"):format(x0, y0, x1, y1)
    local geometry = self.rectangles[key]
    if not geometry then
        geometry = self:make(Tessellator.shape({
            fills = { {
                kind = "solid", color = WHITE,
                edges = { x0, y0, x1, y0, x1, y0, x1, y1, x1, y1, x0, y1, x0, y1, x0, y0 },
            } },
            lines = {},
        }))
        self.rectangles[key] = geometry
    end
    return geometry
end

-- Same answers as GeometryCache:get.
function requestShape(cache, shapes, file, id)
    local bytes, tagType, morphRatio, fonts = file:shapeTag(id)
    if not bytes then
        shapes[id] = false
        return false
    end

    local payload = { bytes = bytes, type = tagType, morph = morphRatio, fonts = fonts }
    if cache.isHurried then
        shapes[id] = geometryOf(cache, file, id, GeometryBuilder.build(payload))
        return shapes[id]
    end

    shapes[id] = PENDING
    local context = { cache = cache, file = file, id = id }
    ComputePool:submit("shape", payload, onShape, context)
    return nil
end

function onShape(answer, request)
    local cache, file, id = request.cache, request.file, request.id
    cache.byFile[file][id] = geometryOf(cache, file, id, answer)
    cache.version = cache.version + 1
    arrived(cache, file)
end

-- One less to wait for in the preload of `file`, if there is one.
function arrived(cache, file)
    local wait = cache.waits[file]
    if not wait then
        return
    end
    wait.left = wait.left - 1
    if wait.left <= 0 then
        cache.waits[file] = nil
        wait.done()
    end
end

-- What the renderer uses of the answer of a worker about the shape `id` of `file` (both nil for
-- what is of no file), or false when there is nothing to draw.
function geometryOf(cache, file, id, answer)
    if answer.error then
        print(("shape %s: %s"):format(id, answer.error))
        return false
    end
    if not answer.data then
        return false
    end

    local vertices = Vertex.cast(answer.data)
    if #answer.paints > 0 then
        setPaints(vertices, answer.count, globalPaints(cache.atlas, file, answer.paints))
    end
    return {
        vertices = vertices,
        count = answer.count,
        indices = Vertex.castIndices(answer.indices),
        indexCount = answer.indexCount,

        -- the pointers above do not keep the memory they point to alive: these do
        vertexData = answer.data,
        indexData = answer.indices,
    }
end

-- Paint of the shape -> paint of the atlas. 0, the solid color, is the same in both.
function globalPaints(atlas, file, paints)
    local map = { [0] = 0 }
    for i, paint in ipairs(paints) do
        if paint.kind == "bitmap" then
            map[i] = atlas:bitmap(file, paint.id, paint.repeating)
        else
            map[i] = atlas:gradient(paint.kind, paint.stops)
        end
    end
    return map
end

function setPaints(vertices, count, map)
    for i = 0, count - 1 do
        vertices[i].paint = map[vertices[i].paint]
    end
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Turns what a Loader asked for into something that shows: the bytes of a SWF become a File (read
-- on a worker), a Movie and the clip of its main timeline; those of a picture, a Bitmap.
-- It knows nothing of events: flash/display/loader.lua listens.
MovieLoader = {}

-- What a SWF starts with: as it is, with zlib and with LZMA.
local SWF = { FWS = true, CWS = true, ZWS = true }
local MAX_KEPT = 200 -- files kept read, for when they are asked for again

local files = {} -- key -> File
local order = {} -- keys, the oldest first

local read, keep, readPicture, onRead

-- Calls done(result, context), with { node, movie, error }: what to show, whose Movie it is.
-- `domain` is where the classes go; the one of the Movie can be another (see Movie.load).
function MovieLoader.load(bytes, domain, done, context)
    Jobs.run(read, onRead, { bytes = bytes, domain = domain, done = done, context = context })
end

-- Runs in a coroutine: it can wait for the workers.
function read(request)
    local bytes = request.bytes
    if not SWF[bytes:sub(1, 3)] then
        return readPicture(bytes)
    end

    -- the same bytes are read only once
    local answer = Jobs.await(ComputePool, "inflate", { bytes = bytes })
    if answer.error or not answer.body then
        return { error = answer.error or "unsupported swf" }
    end
    local file = files[answer.key]
    if not file then
        file = File(bytes, answer.body)
        file.key = answer.key
        keep(file)
    end
    FontBook.addFile(file)
    if not Settings.lazyShapes then
        Renderer.shared().geometry:preload(file, Jobs.resumer())
        Jobs.suspend()
    end

    -- the clip of the whole file is character 0
    local movie = Movie.load(file, request.domain)
    local node = MovieClip(movie, file.root, 0)
    node.scale9Grid = nil -- a file can only give one to its sprites, not to itself
    node.class = movie:classOf(0)
    node.isRoot = true
    return { node = node, movie = movie }
end

-- For when the same bytes come again.
function keep(file)
    files[file.key] = file
    order[#order + 1] = file.key
    if #order > MAX_KEPT then
        files[table.remove(order, 1)] = nil
    end
end

function readPicture(bytes)
    local answer = Jobs.await(ComputePool, "decode", { bytes = bytes })
    if answer.error then
        return { error = "Loaded file is an unknown type." }
    end
    local image = love.graphics.newImage(answer.image)
    local pixels = BitmapPixels(image:getWidth(), image:getHeight(), true, 0)
    pixels.image = image
    local node = Bitmap()
    node:setPixels(pixels)
    return { node = node }
end

-- Only for a `read` that got to its end: one that failed is just printed (see Jobs.run), and
-- whoever asked for the file is not told.
function onRead(result, request)
    request.done(result, request.context)
end

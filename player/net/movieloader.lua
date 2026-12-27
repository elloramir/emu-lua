-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Turns what a Loader asked for into something that shows: the bytes of a SWF become a File (read
-- on a worker), a Movie and the clip of its main timeline; those of a picture, a Bitmap.
-- It knows nothing of events: flash/display/loader.lua listens.
MovieLoader = {}

-- What a SWF starts with: as it is, with zlib and with LZMA.
local SWF = { FWS = true, CWS = true, ZWS = true }
-- The movies read last are kept, for when they are asked for again: up to so many, and so many
-- bytes of them. The classes and the timelines of a small one take ten times its bytes.
local MAX_MOVIES = 24
local MAX_KEPT = 8 * 1024 * 1024

local files = setmetatable({}, { __mode = "v" }) -- key -> File, while something uses it
local recent = {} -- the movies that are kept, the oldest first
local recentBytes = 0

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
        files[file.key] = file
    end
    FontBook.addFile(file)
    if not Settings.lazyShapes then
        Renderer.shared().geometry:preload(file, Jobs.resumer())
        Jobs.suspend()
    end

    -- the clip of the whole file is character 0
    local movie = Movie.load(file, request.domain)
    keep(movie)
    local node = MovieClip(movie, file.root, 0)
    node.scale9Grid = nil -- a file can only give one to its sprites, not to itself
    node.class = movie:classOf(0)
    node.isRoot = true
    return { node = node, movie = movie }
end

-- Puts a movie at the end of the recent ones, and lets go of the oldest that do not fit.
function keep(movie)
    for i, other in ipairs(recent) do
        if other == movie then
            table.remove(recent, i)
            recentBytes = recentBytes - #movie.file.body
            break
        end
    end
    recent[#recent + 1] = movie
    recentBytes = recentBytes + #movie.file.body
    while #recent > MAX_MOVIES or recentBytes > MAX_KEPT do
        recentBytes = recentBytes - #table.remove(recent, 1).file.body
    end
end

function readPicture(bytes)
    local answer = Jobs.await(ComputePool, "decode", { bytes = bytes })
    if answer.error then
        return { error = "Loaded file is an unknown type." }
    end
    local decoded = Pixels(answer.width, answer.height, answer.block)
    local image = Texture(decoded)
    decoded:release()
    local pixels = BitmapPixels(image.width, image.height, true, 0)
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

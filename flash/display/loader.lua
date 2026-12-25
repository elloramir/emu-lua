-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.Loader: loads SWFs and pictures from an address or from bytes. Its node is a
-- container of one thing, what it loaded. It tells how it goes through its LoaderInfo
-- (flash/display/loaderinfo.lua). The work is in player/net/http.lua and
-- player/net/movieloader.lua.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/Loader.html
Loader = DisplayObjectContainer:extend()

Loader.kind = "loader"

local rawget, rawset = rawget, rawset

local NULL = AVMValues.NULL

local OK = 200
local URL_NOT_FOUND = 2035 -- the errorID of all the failures

function Loader:new()
    Loader.super.new(self)
    self.content = nil -- the node of what it loaded
    self.load = nil -- what it is loading, nil when it is done
end

-- What the scripts see.
--
-- The `load` of the node is a table for each load:
--   loader, info   the object of the Loader and its LoaderInfo
--   domain         the AVMDomain that the classes of the file go into
--   http           the request of Http, nil for loadBytes
--   bytes          what loadBytes was given, only until the reading starts
--   size           how many bytes there are, from then on
-- An answer that comes late finds another table there, or none, and knows that nobody waits for it.

local methods, getters = {}, {}

local newNode, resetInfo, beginLoad, domainFor, onBytes, onBytesOfScript, readFile, onRead
local describeMovie, tellComplete, tellProgress, fail, stopLoad, clearContent

function getters.contentLoaderInfo(this)
    return LoaderInfo.of(this)
end

function getters.content(this)
    return Script.of(rawget(this, "__node").content)
end

function getters.uncaughtErrorEvents(this)
    return LoaderInfo.of(this).uncaughtErrorEvents
end

function methods.load(this, request, context)
    local info = resetInfo(this)
    info.url = request.url
    local load = beginLoad(this, info, context)
    load.http = Http.request(request.url, nil, onBytes, load)
end

-- The bytes are taken now: the script can change its ByteArray right after.
function methods.loadBytes(this, bytes, context)
    local load = beginLoad(this, resetInfo(this), context)
    load.bytes = rawget(bytes, "__buffer"):text()
    Player.later(onBytesOfScript, load)
end

function methods.close(this)
    stopLoad(this)
end

function methods.unload(this)
    stopLoad(this)
    clearContent(this)
end

methods.unloadAndStop = methods.unload

function newNode()
    return Loader()
end

-- Leaves the loader empty, for another load. Answers its LoaderInfo.
function resetInfo(loader)
    stopLoad(loader)
    clearContent(loader)
    local info = LoaderInfo.of(loader)
    info.bytesLoaded, info.bytesTotal = 0, 0
    info.content = NULL
    return info
end

function beginLoad(loader, info, context)
    local load = { loader = loader, info = info, domain = domainFor(context) }
    rawget(loader, "__node").load = load
    return load
end

-- The domain that the classes of the file go into. `context` is a LoaderContext, null or nil.
function domainFor(context)
    if context ~= nil and context ~= NULL and context.applicationDomain ~= NULL then
        return rawget(context.applicationDomain, "__domain")
    end
    -- without one, a new domain under the one of who loads
    return AVMDomain(AVMCompiler.callingDomain() or Player.domain)
end

function onBytes(response, load)
    if response.code ~= OK then
        fail(load, "Error #2035: URL Not Found. URL: " .. AVMValues.text(load.info.url))
        return
    end
    Events.fire(load.info, "Event", "open")
    tellProgress(load.info, 0, #response.body)
    readFile(load, response.body)
end

function onBytesOfScript(load)
    local bytes = load.bytes
    load.bytes = nil
    readFile(load, bytes)
end

function readFile(load, bytes)
    if rawget(load.loader, "__node").load ~= load then
        return
    end
    load.size = #bytes
    MovieLoader.load(bytes, load.domain, onRead, load)
end

-- `result` is of MovieLoader.load: { error } or { movie, node }, with no movie for a picture.
function onRead(result, load)
    local node = rawget(load.loader, "__node")
    if node.load ~= load then
        return -- another load, or none, took its place
    end
    if result.error then
        fail(load, "Error #2124: " .. result.error)
        return
    end

    local info, content = load.info, result.node
    if result.movie then
        describeMovie(load, result.movie)
    else
        info.width, info.height = content.pixels.width, content.pixels.height
        info.contentType = "image/png"
    end

    content.info = info
    node.content = content
    tellProgress(info, load.size, load.size)
    -- its first frame runs before anybody hears that it is there
    Player.show(content, node)

    -- a script of that frame can have asked for something else: nothing is said of this one
    if node.load == load then
        tellComplete(load, content)
    end
end

function describeMovie(load, movie)
    local info = load.info
    -- Movie.load may use another domain that already has these classes. The script's
    -- ApplicationDomain is then pointed at that one.
    if movie.domain ~= load.domain and load.domain.object then
        rawset(load.domain.object, "__domain", movie.domain)
    end
    info.applicationDomain = load.domain.object or ApplicationDomain.of(movie.domain)
    info.width, info.height = movie:size()
    info.frameRate = movie.file.frameRate
    info.contentType = "application/x-shockwave-flash"
end

function tellComplete(load, content)
    local info = load.info
    rawget(load.loader, "__node").load = nil
    info.content = Script.of(content)
    Events.fire(info, "HTTPStatusEvent", "httpStatus", false, { status = OK })
    Events.fire(info, "Event", "init")
    Events.fire(info, "Event", "complete")
end

function tellProgress(info, loaded, total)
    info.bytesLoaded, info.bytesTotal = loaded, total
    Events.fire(info, "ProgressEvent", "progress", false,
        { bytesLoaded = loaded, bytesTotal = total })
end

function fail(load, message)
    rawget(load.loader, "__node").load = nil
    Report.note("load failed: " .. AVMValues.text(load.info.url) .. " " .. message)
    Events.fireIoError(load.info, message, URL_NOT_FOUND)
end

function stopLoad(loader)
    local node = rawget(loader, "__node")
    if not node.load then
        return
    end
    if node.load.http then
        Http.cancel(node.load.http)
    end
    node.load = nil
end

function clearContent(loader)
    local node = rawget(loader, "__node")
    local content = node.content
    if not content then
        return
    end
    node.content = nil
    if content.parent == node then
        Script.onRemoved(content)
        node:remove(content)
    end
    local info = LoaderInfo.of(loader)
    info.content = NULL
    Events.fire(info, "Event", "unload")
end

Bridge.Loader = {
    methods = methods,
    getters = getters,
    newNode = newNode,
}

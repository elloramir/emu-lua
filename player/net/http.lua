-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Every request a script makes. An address can be http(s), a local file, or relative to the SWF
-- that was opened (Http.base). The SWFs and the pictures fetched with a plain GET are kept in
-- data/cache/.
Http = {}

local CACHE = "cache/"
local CACHE_AGE = 30 * 24 * 60 * 60 -- seconds: an older file is asked for again
-- what is kept, by how the address ends
local KEPT = { swf = true, jpg = true, jpeg = true, png = true, gif = true }
-- What a browser with the player sends, as sites turn away the ones they do not know. The version is
-- the one of Capabilities (flash/system/capabilities.lua).
local USER_AGENT = "Mozilla/5.0 (%s; rv:140.0) Gecko/20100101 Firefox/140.0"
local SYSTEMS = {
    Linux = "X11; Linux x86_64",
    Windows = "Windows NT 10.0; Win64; x64",
    OSX = "Macintosh; Intel Mac OS X 10.15",
}
local FLASH_VERSION = "32,0,0,465"
local OK, NOT_FOUND = 200, 404 -- of HTTP, for the local files too
local NO_ANSWER = 0

Http.base = nil -- the address of the root SWF

local resolve, askPlugins, readLocal, cachePathOf, isFresh, readCached
local addHeaders, onLocalAnswer, onResponse, answer

-- Whether an address is http or https. It can be nil.
function Http.isRemote(address)
    return address ~= nil and address:find("^https?://") ~= nil
end

-- `options` as in Fetch.call: method, data, headers. Calls callback(response, context), where the
-- response is { code, body }, code 0 when there was no answer. Answers the request, for
-- Http.cancel.
function Http.request(url, options, callback, context)
    url = resolve(url)
    options = options or {}
    -- `path` is the file of the cache it goes to, nil for what is not kept
    local request = {
        callback = callback,
        context = context,
        isCancelled = false,
        path = nil,
        url = nil, -- what was asked for in the end
    }

    -- a plugin can answer it, or change what is asked for
    local found
    url, options, found = askPlugins(url, options)
    request.url = url
    if found then
        Player.later(onLocalAnswer, { request = request, response = found })
        return request
    end

    -- a movie from the net can not read the files of this machine
    if not Http.isRemote(url) then
        local bytes = not Http.isRemote(Http.base) and readLocal(url)
        local response = bytes and { code = OK, body = bytes } or { code = NOT_FOUND, body = "" }
        Player.later(onLocalAnswer, { request = request, response = response })
        return request
    end

    -- it can be in the cache
    local isPlainGet = (options.method or "GET"):upper() == "GET" and (options.data or "") == ""
    if isPlainGet then
        request.path = cachePathOf(url)
        if request.path and Settings.cache and isFresh(request.path) then
            Jobs.run(readCached, answer, request)
            return request
        end
    end

    -- or else it is asked to the net
    addHeaders(options)
    Fetch.call((url:gsub(" ", "%%20")), options, onResponse, request)
    return request
end

-- The callback of `request` is not called any more.
function Http.cancel(request)
    request.isCancelled = true
end

-- How many bytes are kept.
function Http.cacheSize()
    local size = 0
    for _, name in ipairs(Files.list(CACHE)) do
        local info = Files.info(CACHE .. name)
        size = size + (info and info.size or 0)
    end
    return size
end

function Http.clearCache()
    for _, name in ipairs(Files.list(CACHE)) do
        Files.remove(CACHE .. name)
    end
end

-- `address` as seen from Http.base: "gear/sword.swf" -> "https://example.com/gear/sword.swf".
function resolve(address)
    -- one that starts at the root of a disk is whole, and so is one with its protocol
    local isFromRoot = address:sub(1, 1) == "/"
    local isFromDisk = address:find("^%a:[/\\]") ~= nil -- C:/ of Windows
    local hasProtocol = address:find("^%a[%w+.-]+:") ~= nil
    if hasProtocol or isFromDisk or (isFromRoot and not Http.isRemote(Http.base)) then
        return address
    end

    local base = (Http.base or ""):gsub("[?#].*$", "")
    if isFromRoot then
        return base:match("^(%a+://[^/]+)") .. address
    end
    return (base:match("^(.*/)") or "") .. address
end

-- The address and the options after the plugins saw them, and the answer when there is one already.
function askPlugins(url, options)
    local asked = { url = url, options = options, body = nil }
    if not Hooks.fire("request", asked) then
        return url, options, { code = NO_ANSWER, body = "" }
    end
    local found = asked.body and { code = OK, body = asked.body } or nil
    return asked.url, asked.options, found
end

-- The headers of the movie stay, with the ones the player itself adds.
function addHeaders(options)
    local headers = options.headers or {}
    options.headers = headers
    headers["User-Agent"] = USER_AGENT:format(SYSTEMS[ffi.os] or SYSTEMS.Linux)
    headers["x-flash-version"] = FLASH_VERSION
    if Http.isRemote(Http.base) then
        headers["Referer"] = Http.base
    end
end

-- The bytes of a file of the disk, nil when it can not be read.
function readLocal(path)
    local file = io.open((path:gsub("^file://", "")), "rb")
    if not file then
        return nil
    end
    local bytes = file:read("*a")
    file:close()
    return bytes
end

-- Nil for what is not kept. The name is a hash: nothing of the address can leave the folder.
function cachePathOf(url)
    local extension = url:gsub("[?#].*$", ""):lower():match("%.(%w+)$")
    if not KEPT[extension] then
        return nil
    end
    local name = Bytes.md5(url)
    return CACHE .. name .. "." .. extension
end

function isFresh(path)
    local info = Files.info(path)
    return info ~= nil and os.time() - (info.modified or 0) < CACHE_AGE
end

-- A job: the answer comes in the next update, and does not wait for a frame of the movie.
function readCached(request)
    return { code = OK, body = Files.read(request.path) or "" }
end

function onLocalAnswer(found)
    answer(found.response, found.request)
end

function onResponse(response, request)
    response.code = response.code or 0
    if response.code == OK and request.path and response.body and Settings.cache then
        Files.makeFolder(CACHE)
        Files.write(request.path, response.body)
    end
    answer(response, request)
end

function answer(response, request)
    if not request.isCancelled then
        response.url = request.url
        Hooks.fire("response", response)
        request.callback(response, request.context)
    end
end

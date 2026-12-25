-- Copyright 2026 Elloramir.
-- All rights reserved.

-- Every request a script makes. An address can be http(s), a local file, or relative to the SWF
-- that was opened (Http.base). SWFs fetched with a plain GET are kept in the save directory.
Http = {}

local CACHE = "cache/" -- in the save directory
local USER_AGENT = "emu-lua/0.1"
local OK, NOT_FOUND = 200, 404 -- of HTTP, for the local files too

Http.base = nil -- the address of the root SWF

local resolve, readLocal, cachePathOf, onLocalAnswer, onResponse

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
    local request = { callback = callback, context = context, isCancelled = false, path = nil }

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
        local bytes = request.path and love.filesystem.read(request.path)
        if bytes then
            local response = { code = OK, body = bytes }
            Player.later(onLocalAnswer, { request = request, response = response })
            return request
        end
    end

    -- or else it is asked to the net
    options.headers = options.headers or {}
    options.headers["User-Agent"] = USER_AGENT
    Fetch.call((url:gsub(" ", "%%20")), options, onResponse, request)
    return request
end

-- The callback of `request` is not called any more.
function Http.cancel(request)
    request.isCancelled = true
end

-- `address` as seen from Http.base: "gear/sword.swf" -> "https://example.com/gear/sword.swf".
function resolve(address)
    -- one that starts at the root of a disk is whole, and so is one with its protocol
    local isFromRoot = address:sub(1, 1) == "/"
    local hasProtocol = address:find("^%a[%w+.-]+:") ~= nil
    if hasProtocol or (isFromRoot and not Http.isRemote(Http.base)) then
        return address
    end

    local base = (Http.base or ""):gsub("[?#].*$", "")
    if isFromRoot then
        return base:match("^(%a+://[^/]+)") .. address
    end
    return (base:match("^(.*/)") or "") .. address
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
    if not url:gsub("[?#].*$", ""):lower():find("%.swf$") then
        return nil
    end
    return CACHE .. love.data.encode("string", "hex", love.data.hash("md5", url)) .. ".swf"
end

function onLocalAnswer(answer)
    onResponse(answer.response, answer.request)
end

function onResponse(response, request)
    response.code = response.code or 0
    if response.code == OK and request.path and response.body then
        love.filesystem.createDirectory(CACHE)
        love.filesystem.write(request.path, response.body)
    end
    if not request.isCancelled then
        request.callback(response, request.context)
    end
end

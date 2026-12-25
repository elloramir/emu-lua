-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.net.URLLoader: asks for an address and keeps the answer as text, bytes or variables. The
-- request on its way is in `__request`.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/net/URLLoader.html
local rawget, rawset = rawget, rawset
local NULL = AVMValues.NULL

local net = AVMNatives.package("flash.net")

local FIRST_ERROR = 400 -- the http codes from here on say that it went wrong

local methods = {}

local init, onResponse, readAnswer, tellStreamError

-- A new load takes the place of the one that is on its way.
function methods.load(this, request)
    this:close()
    local url, options = URLRequest.addressAndOptions(request)
    rawset(this, "__request", Http.request(url, options, onResponse, this))
end

function methods.close(this)
    local request = rawget(this, "__request")
    if request then
        Http.cancel(request)
        rawset(this, "__request", nil)
    end
end

function onResponse(response, loader)
    rawset(loader, "__request", nil)
    if response.code == 0 then
        tellStreamError(loader)
        return
    end

    local body = response.body or ""
    Events.fire(loader, "Event", "open")
    loader.bytesLoaded, loader.bytesTotal = #body, #body
    Events.fire(loader, "ProgressEvent", "progress", false,
        { bytesLoaded = #body, bytesTotal = #body })
    loader.data = readAnswer(body, loader.dataFormat)

    -- the body of an error can still be read by who listens to it
    Events.fire(loader, "HTTPStatusEvent", "httpStatus", false, { status = response.code })
    if response.code >= FIRST_ERROR then
        tellStreamError(loader)
        return
    end
    Events.fire(loader, "Event", "complete")
end

-- `format` is one of URLLoaderDataFormat.
function readAnswer(body, format)
    if format == "binary" then
        return ByteArray.of(body)
    elseif format == "variables" then
        return AVMClass.construct(net.URLVariables, body)
    end
    return ByteMethods.withoutMark(body)
end

function tellStreamError(loader)
    Events.fireIoError(loader, "Error #2032: Stream Error.", 2032)
end

function init(this, request)
    if request and request ~= NULL then
        this:load(request)
    end
end

Bridge.URLLoader = {
    init = init,
    slots = {
        data = { nil, nil }, dataFormat = { "String", "text" }, bytesLoaded = { "uint", 0 },
        bytesTotal = { "uint", 0 },
    },
    methods = methods,
}

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.net.URLRequest: what to ask for, and nothing else. Loader, URLLoader and Sound do the
-- asking, with player/net/http.lua. Only URLLoader sends all that a request has, with
-- URLRequest.addressAndOptions: the other two only read its url.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/net/URLRequest.html
URLRequest = {}

local rawget = rawget
local NULL = AVMValues.NULL

local init, headersOf, bodyOf

-- The address and the options that Http.request takes, for a URLRequest.
function URLRequest.addressAndOptions(request)
    local options = { method = request.method, headers = headersOf(request) }
    local url, data = request.url, request.data
    if data == NULL or data == nil then
        return url, options
    end

    -- the data of a GET goes in the address
    if request.method == "GET" then
        local separator = url:find("?", 1, true) and "&" or "?"
        return url .. separator .. bodyOf(data), options
    end
    options.data = bodyOf(data)
    options.headers["Content-Type"] = options.headers["Content-Type"] or request.contentType
    return url, options
end

function headersOf(request)
    local headers, list = {}, request.requestHeaders
    if list ~= NULL then
        for i = 0, list.length - 1 do
            headers[list[i].name] = list[i].value
        end
    end
    return headers
end

-- The bytes of a ByteArray, or whatever else it is as text: URLVariables turn into "a=1&b=2".
function bodyOf(data)
    if type(data) == "table" and rawget(data, "__buffer") then
        return rawget(data, "__buffer"):text()
    end
    return AVMValues.text(data)
end

function init(this, url)
    this.url = url == nil and NULL or url
    this.requestHeaders = AVMArray.empty()
end

Bridge.URLRequest = {
    init = init,
    slots = {
        url = { "String", NULL }, data = { nil, NULL }, method = { "String", "GET" },
        contentType = { "String", "application/x-www-form-urlencoded" },
        requestHeaders = { "object", NULL }, digest = { "String", NULL },
        userAgent = { "String", NULL }, followRedirects = { "Boolean", true },
        manageCookies = { "Boolean", true }, useCache = { "Boolean", true },
        cacheResponse = { "Boolean", true }, idleTimeout = { "Number", 0 },
    },
}

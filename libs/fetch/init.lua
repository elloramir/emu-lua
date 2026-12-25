-- Copyright 2025 Elloramir.
-- All rights reserved under the MIT license.

-- Asynchronous HTTP requests, made by the threads of HttpPool ("http" task).
-- The adapters of this folder (curl, wininet, socket) are loaded by the threads, not here.
-- They define FetchRequest(host, path, port, isSecure, method, headers, data)
-- -> status, body, headers.
-- It must raise an error when the server gives no answer: that is the only failure the worker sees
-- (jobs/tasks/http.lua). Only curl does it, see the FIXME in wininet.lua and in socket.lua.
Fetch = {}

local RETRIES = 2 -- after the first try

local submit, onResponse

-- `options`, all optional: method, data and headers (a table).
-- callback(response, context) runs on the main thread; response is { code, body, headers, error }.
-- `code` is 0, and `error` says why, when the server could not be reached; with an adapter that
-- does not raise the error, `code` is nil and there is no `error`.
function Fetch.call(url, options, callback, context)
    options = options or {}
    submit({
        url = url,
        options = options,
        callback = callback,
        context = context,
        tries = 0,
    })
end

function submit(request)
    local payload = { url = request.url, options = request.options }
    HttpPool:submit("http", payload, onResponse, request)
end

function onResponse(response, request)
    if response.error then
        response.code = 0
    end

    -- only a failure to reach the server is worth another try, an http error is an answer
    local isUnreachable = (response.code or 0) == 0
    if isUnreachable and request.tries < RETRIES then
        request.tries = request.tries + 1
        submit(request)
        return
    end

    if request.callback then
        request.callback(response, request.context)
    end
end

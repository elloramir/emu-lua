-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What the threads of HttpPool do: one request at a time each (see jobs/worker.lua).
bit = require("bit")
ffi = require("ffi")
socket = require("socket")

local ADAPTERS = { Windows = "libs.fetch.wininet", Linux = "libs.fetch.curl" }
local FALLBACK_ADAPTER = "libs.fetch.socket"

local HTTP_PORT, HTTPS_PORT = 80, 443

local parseUrl, formatHeaders

-- { url, options = { method, headers, data } } -> { code, body, headers }
-- When FetchRequest raises an error, code is 0 and `error` has it. An adapter that returns nil, err
-- instead is not noticed: code is nil (see the FIXME in libs/fetch/wininet.lua).
function Tasks.http(task)
    -- loaded here, and not at the top, for a system that has no libcurl: here the failure is the
    -- answer of the request, and there the thread would die, which ends the program (see
    -- checkThreads in jobs/jobpool.lua)
    require(ADAPTERS[love.system.getOS()] or FALLBACK_ADAPTER)

    local host, path, port = parseUrl(task.url)
    local options = task.options or {}
    local method = (options.method or "GET"):upper()
    local headers = formatHeaders(options.headers)
    local data = options.data or ""

    local ok, status, body, answerHeaders =
        pcall(FetchRequest, host, path, port, method, headers, data)
    if not ok then
        return { code = 0, error = tostring(status), headers = "" }
    end
    return { code = status, body = body, headers = answerHeaders or "" }
end

function parseUrl(url)
    local host = url:match("^https?://([^/]+)") or url:match("^[^/]+")
    local path = url:match("^https?://[^/]+(/.*)$") or "/"
    local isSecure = url:sub(1, 5):lower() == "https"
    return host, path, isSecure and HTTPS_PORT or HTTP_PORT
end

function formatHeaders(headers)
    local lines = {}
    for key, value in pairs(headers or {}) do
        lines[#lines + 1] = key .. ": " .. value .. "\r\n"
    end
    return table.concat(lines)
end

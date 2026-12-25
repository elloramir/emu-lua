-- Copyright 2025 Elloramir.
-- All rights over the MIT license.

-- Fetch adapter over LuaSocket, for systems without one of their own.
-- Blocks its worker thread until the answer comes.
-- FIXME: it does not work yet:
--   the worker calls the global FetchRequest, and this file only returns its function
--   it has no TLS, and most urls are https
--   readBody never finds the length of the body
--   when it can not connect or send it returns nil, err, and it has to raise the error (see
--   libs/fetch/init.lua)

socket = require("socket")

local TIMEOUT = 5 -- seconds

local httpRequest, buildRequest, readStatus, readHeaders, readBody

-- `headers` is text, one per line. When the request could not be made: nil, err.
function httpRequest(host, path, port, _, method, headers, data)
    -- connect and ask
    local connection = assert(socket.tcp())
    connection:settimeout(TIMEOUT)

    local ok, err = connection:connect(host, port)
    if not ok then
        return nil, err, nil
    end

    ok, err = connection:send(buildRequest(host, path, method or "GET", headers or "", data or ""))
    if not ok then
        return nil, err, nil
    end

    -- read the answer, in the order it comes
    local status = readStatus(connection)
    local responseHeaders = readHeaders(connection)
    local body = readBody(connection, responseHeaders)
    connection:close()
    return status, body, responseHeaders
end

function buildRequest(host, path, method, headers, data)
    return method .. " " .. path .. " HTTP/1.1\r\n"
        .. "Host: " .. host .. "\r\n"
        .. headers
        .. "Connection: close\r\n"
        .. "Content-Length: " .. #data .. "\r\n"
        .. "\r\n"
        .. data
end

function readStatus(connection)
    local line = assert(connection:receive("*l"))
    return tonumber(line:match("(%d%d%d)"))
end

function readHeaders(connection)
    local lines = {}
    local line = connection:receive("*l")
    while line and line ~= "" do
        lines[#lines + 1] = line .. "\n"
        line = connection:receive("*l")
    end
    return table.concat(lines)
end

function readBody(connection, headers)
    -- FIXME: `headers` is text, so this lookup always gives nil and the body is always empty
    local length = tonumber(headers["Content-Length"]) or 0
    if length == 0 then
        return ""
    end
    return assert(connection:receive(length))
end

return httpRequest

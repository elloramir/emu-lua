-- Copyright 2025 Elloramir.
-- All rights over the MIT license.

-- Fetch adapter over WinINet (Windows). Blocks its worker thread until the answer comes.
-- Needs the global `ffi`. Reference: https://learn.microsoft.com/windows/win32/wininet/

local AGENT = "LuaJIT/WinINet Client"

-- constants of wininet.h
local INTERNET_OPEN_TYPE_DIRECT   = 1
local INTERNET_SERVICE_HTTP       = 3
local INTERNET_FLAG_SECURE        = 0x00800000 -- SSL/TLS
local INTERNET_FLAG_NO_COOKIES    = 0x00080000 -- those of the person are not sent
local INTERNET_FLAG_NO_CACHE_WRITE = 0x04000000
local INTERNET_FLAG_RELOAD        = 0x80000000 -- from the server, and not from the cache
local HTTP_QUERY_STATUS_CODE      = 19
local HTTP_QUERY_RAW_HEADERS_CRLF = 22

local STATUS_SIZE  = 16 -- bytes
local HEADERS_SIZE = 4096 -- bytes; longer headers are given up
local READ_SIZE    = 4096 -- bytes

local wininet = ffi.load("wininet")

ffi.cdef[[
typedef void* HINTERNET;
typedef unsigned long DWORD;
typedef uintptr_t DWORD_PTR;
typedef const char* LPCSTR;
typedef char* LPSTR;
typedef void* LPVOID;
typedef int BOOL;

HINTERNET InternetOpenA(
  LPCSTR lpszAgent,
  DWORD dwAccessType,
  LPCSTR lpszProxy,
  LPCSTR lpszProxyBypass,
  DWORD dwFlags
);

HINTERNET InternetConnectA(
  HINTERNET hInternet,
  LPCSTR lpszServerName,
  DWORD nServerPort,
  LPCSTR lpszUsername,
  LPCSTR lpszPassword,
  DWORD dwService,
  DWORD dwFlags,
  DWORD_PTR dwContext
);

HINTERNET HttpOpenRequestA(
  HINTERNET hConnect,
  LPCSTR lpszVerb,
  LPCSTR lpszObjectName,
  LPCSTR lpszVersion,
  LPCSTR lpszReferer,
  LPCSTR* lplpszAcceptTypes,
  DWORD dwFlags,
  DWORD_PTR dwContext
);

BOOL HttpSendRequestA(
  HINTERNET hRequest,
  LPCSTR lpszHeaders,
  DWORD dwHeadersLength,
  LPVOID lpOptional,
  DWORD dwOptionalLength
);

BOOL InternetReadFile(
  HINTERNET hFile,
  LPVOID lpBuffer,
  DWORD dwNumberOfBytesToRead,
  DWORD* lpdwNumberOfBytesRead
);

BOOL InternetCloseHandle(
  HINTERNET hInternet
);

BOOL HttpQueryInfoA(
  HINTERNET hRequest,
  DWORD dwInfoLevel,
  LPVOID lpBuffer,
  DWORD* lpdwBufferLength,
  DWORD* lpdwIndex
);

DWORD GetLastError();
]]

local openRequest, sendRequest, queryInfo, readBody, closeHandles

-- `headers` is text, one per line. Raises an error when the server can not be reached.
function FetchRequest(host, path, port, isSecure, method, headers, data)
    -- open and send; an error leaves nothing open
    local handles, err = openRequest(host, path, port, isSecure, method or "GET")
    if not handles then
        error(err)
    end

    err = sendRequest(handles.request, headers or "", data or "")
    if err then
        closeHandles(handles)
        error(err)
    end

    -- read the answer
    local status = tonumber(queryInfo(handles.request, HTTP_QUERY_STATUS_CODE, STATUS_SIZE))
    local rawHeaders = queryInfo(handles.request, HTTP_QUERY_RAW_HEADERS_CRLF, HEADERS_SIZE)
    local body = readBody(handles.request)
    closeHandles(handles)
    return status, body, rawHeaders
end

-- A request lives inside a connection, that lives inside a session. Returns the three, or nil, err.
function openRequest(host, path, port, isSecure, method)
    -- the session -> the connection to the server
    local handles = {}
    handles.session = wininet.InternetOpenA(AGENT, INTERNET_OPEN_TYPE_DIRECT, nil, nil, 0)
    if handles.session == nil then
        return nil, "InternetOpenA failed"
    end

    handles.connection = wininet.InternetConnectA(handles.session, host, port, nil, nil,
        INTERNET_SERVICE_HTTP, 0, 0)
    if handles.connection == nil then
        closeHandles(handles)
        return nil, "InternetConnectA failed"
    end

    -- the request, over TLS when it is https
    local flags = bit.bor(INTERNET_FLAG_NO_COOKIES, INTERNET_FLAG_NO_CACHE_WRITE,
        INTERNET_FLAG_RELOAD)
    if isSecure then
        flags = bit.bor(flags, INTERNET_FLAG_SECURE)
    end
    handles.request = wininet.HttpOpenRequestA(handles.connection, method, path,
        nil, nil, nil, flags, 0)
    if handles.request == nil then
        closeHandles(handles)
        return nil, "HttpOpenRequestA failed"
    end
    return handles
end

-- Returns the error, if any.
function sendRequest(request, headers, data)
    -- the api wants a pointer it could write to, which a Lua string is not
    local buffer = nil
    if #data > 0 then
        buffer = ffi.new("char[?]", #data)
        ffi.copy(buffer, data, #data)
    end

    local ok = wininet.HttpSendRequestA(request, headers, #headers, buffer, #data)
    if ok == 0 then
        return "HttpSendRequestA failed (Error " .. ffi.C.GetLastError() .. ")"
    end
    return nil
end

-- One piece of information about the answer, as text.
-- Nil when it fails or does not fit in `size` bytes.
function queryInfo(request, info, size)
    local buffer = ffi.new("char[?]", size)
    local length = ffi.new("DWORD[1]", size)
    local index = ffi.new("DWORD[1]", 0)
    local ok = wininet.HttpQueryInfoA(request, info, buffer, length, index)
    if ok == 0 then
        return nil
    end
    return ffi.string(buffer, length[0])
end

function readBody(request)
    local chunks = {}
    local buffer = ffi.new("char[?]", READ_SIZE)
    local length = ffi.new("DWORD[1]")
    while wininet.InternetReadFile(request, buffer, READ_SIZE, length) ~= 0 and length[0] > 0 do
        chunks[#chunks + 1] = ffi.string(buffer, length[0])
    end
    return table.concat(chunks)
end

-- Closes the ones that were opened, the inner first.
function closeHandles(handles)
    if handles.request ~= nil then
        wininet.InternetCloseHandle(handles.request)
    end
    if handles.connection ~= nil then
        wininet.InternetCloseHandle(handles.connection)
    end
    wininet.InternetCloseHandle(handles.session)
end

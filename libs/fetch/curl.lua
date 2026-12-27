-- Copyright 2025 Elloramir.
-- All rights reserved under the MIT license.

-- Fetch adapter over libcurl (Linux and macOS). Blocks its worker thread until the answer comes.
-- Needs the global `ffi`. Reference: https://curl.se/libcurl/c/

local BUFFER_SIZE = 524288 -- bytes

-- flags of dlopen (bits/dlfcn.h of glibc)
local RTLD_NOW      = 0x00002
local RTLD_NODELETE = 0x01000

local curl = ffi.load("curl")

ffi.cdef[[
void* dlopen(const char* file, int mode);

typedef void CURL;
typedef int CURLcode;

CURL* curl_easy_init();
CURLcode curl_easy_setopt(CURL* curl, int option, ...);
CURLcode curl_easy_perform(CURL* curl);
void curl_easy_cleanup(CURL* curl);
void curl_easy_reset(CURL* curl);
CURLcode curl_easy_getinfo(CURL* curl, int info, ...);

typedef size_t (*curl_write_callback)(char *ptr, size_t size, size_t nmemb, void *userdata);

enum {
    CURLOPT_URL = 10002,
    CURLOPT_NOSIGNAL = 99,
    CURLOPT_BUFFERSIZE = 98,
    CURLOPT_FOLLOWLOCATION = 52,
    CURLOPT_CUSTOMREQUEST = 10036,
    CURLOPT_HTTPHEADER = 10023,
    CURLOPT_POSTFIELDS = 10015,
    CURLOPT_WRITEFUNCTION = 20011,
    CURLOPT_WRITEDATA = 10001,
    CURLOPT_HEADERFUNCTION = 20079,
    CURLOPT_HEADERDATA = 10029,

    CURLINFO_RESPONSE_CODE = 0x200002
};

struct curl_slist {
    char *data;
    struct curl_slist *next;
};

struct curl_slist* curl_slist_append(struct curl_slist *list, const char *string);
void curl_slist_free_all(struct curl_slist *list);
]]

-- curl's TLS libraries leave destructors to run when this thread ends. Without this, closing the
-- thread's Lua state unloads them first and the program crashes (segfault) on quit.
ffi.C.dlopen("libcurl.so", bit.bor(RTLD_NOW, RTLD_NODELETE))

-- One handle for the whole thread: curl keeps the connection (and the TLS session) of the last
-- request in it, so the next one to the same host does not pay the handshake again.
-- The callbacks are made once too.
local handle, bodyCallback, headerCallback
local bodyChunks, headerChunks = {}, {}

local openHandle, setOption, setFlag, toHeaderList, onBodyChunk, onHeaderChunk

-- `headers` is text, one per line. Raises an error when the server can not be reached.
function FetchRequest(host, path, port, isSecure, method, headers, data)
    if not handle then
        openHandle()
    end
    curl.curl_easy_reset(handle) -- the options, not the connection

    -- where to go and how
    local scheme = isSecure and "https" or "http"
    local url = ("%s://%s:%d%s"):format(scheme, host, port, path or "/")
    setOption(ffi.C.CURLOPT_URL, url)
    setOption(ffi.C.CURLOPT_CUSTOMREQUEST, method or "GET")
    setFlag(ffi.C.CURLOPT_NOSIGNAL, 1) -- curl's timeouts by signal are not safe with threads
    setFlag(ffi.C.CURLOPT_FOLLOWLOCATION, 1)
    setFlag(ffi.C.CURLOPT_BUFFERSIZE, BUFFER_SIZE)

    -- what to send
    local headerList = toHeaderList(headers)
    if headerList then
        setOption(ffi.C.CURLOPT_HTTPHEADER, headerList)
    end
    if data and data ~= "" then
        -- curl keeps the pointer, not a copy; `data` lives until this function ends
        setOption(ffi.C.CURLOPT_POSTFIELDS, data)
    end

    -- what to do with the answer
    bodyChunks, headerChunks = {}, {}
    setOption(ffi.C.CURLOPT_WRITEFUNCTION, bodyCallback)
    setOption(ffi.C.CURLOPT_WRITEDATA, nil)
    setOption(ffi.C.CURLOPT_HEADERFUNCTION, headerCallback)
    setOption(ffi.C.CURLOPT_HEADERDATA, nil)

    local result = curl.curl_easy_perform(handle)
    if headerList then
        curl.curl_slist_free_all(headerList)
    end
    if result ~= 0 then
        error("CURL request failed with code: " .. tonumber(result))
    end

    local status = ffi.new("long[1]")
    curl.curl_easy_getinfo(handle, ffi.C.CURLINFO_RESPONSE_CODE, status)
    return tonumber(status[0]), table.concat(bodyChunks), table.concat(headerChunks)
end

function openHandle()
    handle = curl.curl_easy_init()
    if handle == nil then
        error("Failed to initialize curl")
    end
    bodyCallback = ffi.cast("curl_write_callback", onBodyChunk)
    headerCallback = ffi.cast("curl_write_callback", onHeaderChunk)
end

function setOption(option, value)
    curl.curl_easy_setopt(handle, option, value)
end

-- curl reads numbers as C longs; a Lua number would go through the varargs as a double.
function setFlag(option, value)
    curl.curl_easy_setopt(handle, option, ffi.cast("long", value))
end

function toHeaderList(headers)
    local headerList = nil
    for line in (headers or ""):gmatch("[^\r\n]+") do
        headerList = curl.curl_slist_append(headerList, line)
    end
    return headerList
end

-- A write callback answers how many bytes it took: less than all of them aborts the request.
function onBodyChunk(bytes, size, count)
    local length = size * count
    bodyChunks[#bodyChunks + 1] = ffi.string(bytes, length)
    return length
end

function onHeaderChunk(bytes, size, count)
    local length = size * count
    headerChunks[#headerChunks + 1] = ffi.string(bytes, length)
    return length
end

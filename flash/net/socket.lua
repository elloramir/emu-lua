-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.net.Socket, over player/net/socketlink.lua (in `__socket`, nil when it is closed). It reads
-- and writes with the methods it shares with ByteArray (ByteMethods): the bytes that arrive are in
-- `__buffer`, and the ones to send in `__outbox` until the flush.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/net/Socket.html
local rawget, rawset = rawget, rawset
local NULL = AVMValues.NULL

local methods, getters, setters = {}, {}, {}
ByteMethods.addTo(methods, getters, setters)

local init, newBuffers, onOpen, onData, onClose

function newBuffers(this)
    rawset(this, "__buffer", ByteBuffer())
    rawset(this, "__outbox", ByteBuffer())
end

function methods.connect(this, host, port)
    newBuffers(this)
    local old = rawget(this, "__socket")
    if old then
        old:close()
    end
    rawset(this, "__socket", SocketLink(host, port, {
        onOpen = onOpen, onData = onData, onClose = onClose, context = this,
    }))
end

function methods.flush(this)
    local link, outbox = rawget(this, "__socket"), rawget(this, "__outbox")
    if not link then
        AVMRuntime.throw("IOError", 2002, "Operation attempted on invalid socket.")
    end
    if outbox.length > 0 then
        link:send(outbox:text())
        rawset(this, "__outbox", ByteBuffer())
    end
end

-- Closing it here fires no event: "close" is only for when the other side leaves.
function methods.close(this)
    local link = rawget(this, "__socket")
    if link then
        link:close()
        rawset(this, "__socket", nil)
    end
end

function getters.connected(this)
    local link = rawget(this, "__socket")
    return link ~= nil and link.isOpen
end

function getters.bytesPending(this)
    return rawget(this, "__outbox").length
end

function onOpen(this, problem)
    if problem then
        Events.fireIoError(this, "Error #2031: Socket Error. " .. problem, 2031)
        return
    end
    Events.fire(this, "Event", "connect")
end

-- Puts the bytes after the ones that were not read yet, and leaves the script reading where it was.
function onData(this, bytes)
    local buffer = rawget(this, "__buffer")
    buffer:compact()
    local position = buffer.position
    buffer.position = buffer.length
    buffer:write(bytes)
    buffer.position = position
    Events.fire(this, "ProgressEvent", "socketData", false, { bytesLoaded = #bytes })
end

function onClose(this)
    rawset(this, "__socket", nil)
    Events.fire(this, "Event", "close")
end

function init(this, host, port)
    if host and host ~= NULL then
        this:connect(host, port)
    end
end

Bridge.Socket = {
    allocate = newBuffers,
    init = init,
    slots = { timeout = { "uint", 20000 }, objectEncoding = { "uint", 3 } },
    methods = methods,
    getters = getters,
    setters = setters,
}

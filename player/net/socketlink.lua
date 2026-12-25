-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A TCP connection that never waits. The name of the host is resolved on a worker; the rest is
-- looked at once a frame.
-- Reference: https://lunarmodules.github.io/luasocket/tcp.html
SocketLink = Object:extend()

local READ_SIZE = 65536 -- bytes per frame
local TIMEOUT = 20 -- seconds to connect

local links = {} -- the ones in use, as keys

local onResolved, finishOpening, opened, exchange, dropped

-- `owner` is { onOpen(context, problem), onData(context, bytes), onClose(context), context }.
-- `problem` is a text when it could not connect, nil when it could. onClose is only for when the
-- other side leaves.
function SocketLink:new(host, port, owner)
    self.owner = owner
    self.port = port
    self.address = nil -- of the host, when it is known
    self.socket = nil -- made then too
    self.isOpen = false
    self.isClosed = false
    self.outbox = "" -- bytes that wait to be sent
    self.deadline = love.timer.getTime() + TIMEOUT
    links[self] = true
    HostPool:submit("resolve", { host = host }, onResolved, self)
end

-- Once a frame.
function SocketLink.update()
    -- who is called can open and close others
    local list = {}
    for link in pairs(links) do
        list[#list + 1] = link
    end
    for _, link in ipairs(list) do
        if link.socket and link.isOpen then
            exchange(link)
        elseif link.socket then
            finishOpening(link)
        end
    end
end

function SocketLink:send(bytes)
    self.outbox = self.outbox .. bytes
end

function SocketLink:close()
    self.isClosed = true
    self.isOpen = false
    links[self] = nil
    if self.socket then
        self.socket:close()
        self.socket = nil
    end
end

function onResolved(answer, link)
    if link.isClosed then
        return
    end
    if not answer.address then
        opened(link, answer.err or answer.error or "unknown host")
        return
    end
    link.address = answer.address
    link.socket = socket.tcp()
    link.socket:settimeout(0)
    link.socket:setoption("tcp-nodelay", true)
    link.socket:connect(link.address, link.port) -- it answers "timeout": it goes on by itself
end

-- A socket gets writable when the attempt ends, well or not. Connecting again tells which.
function finishOpening(link)
    local _, writable = socket.select(nil, { link.socket }, 0)
    if not writable[link.socket] then
        if love.timer.getTime() > link.deadline then
            opened(link, "timeout")
        end
        return
    end
    local ok, err = link.socket:connect(link.address, link.port)
    if ok or err == "already connected" then
        opened(link, nil)
    else
        opened(link, tostring(err))
    end
end

-- The attempt ended: `problem` is nil when it is connected.
function opened(link, problem)
    link.isOpen = not problem
    if problem then
        link:close()
    end
    link.owner.onOpen(link.owner.context, problem)
end

-- Sends what the system takes, and hands over what came.
function exchange(link)
    if #link.outbox > 0 then
        local sent, err, partial = link.socket:send(link.outbox)
        if err and err ~= "timeout" then
            dropped(link)
            return
        end
        link.outbox = link.outbox:sub((sent or partial) + 1)
    end

    local data, err, partial = link.socket:receive(READ_SIZE)
    data = data or partial
    if data and #data > 0 then
        link.owner.onData(link.owner.context, data)
    end
    if err == "closed" and not link.isClosed then -- who got the data can have closed it
        dropped(link)
    end
end

-- The other side left.
function dropped(link)
    link:close()
    link.owner.onClose(link.owner.context)
end

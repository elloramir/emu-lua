-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A TCP connection that never waits. The name of the host is resolved on a worker; the rest is
-- looked at once a frame. What comes and goes passes by the plugins first (api/net.lua).
-- Reference: https://lunarmodules.github.io/luasocket/tcp.html
SocketLink = Object:extend()

local READ_SIZE = 65536 -- bytes per frame
local TIMEOUT = 20 -- seconds to connect

local links = {} -- the ones in use, as keys

local onResolved, finishOpening, opened, exchange, handOver, dropped

-- `owner` is { onOpen(context, problem), onData(context, bytes), onClose(context), context }.
-- `problem` is a text when it could not connect, nil when it could. onClose is only for when the
-- other side leaves.
function SocketLink:new(host, port, owner)
    self.owner = owner
    self.host, self.port = host, port
    self.address = nil -- of the host, when it is known
    self.socket = nil -- made then too
    self.isOpen = false
    self.isClosed = false
    self.outbox = "" -- bytes that wait to be sent

    -- for api/net.lua
    self.held = { In = "", Out = "" } -- the start of a message whose end did not come yet
    self.injected = {} -- messages of the plugins for who has the connection
    self.isBetweenMessages = true -- it got the last one whole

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
    self:write(Net.filter(self, "Out", bytes))
end

-- The same, with nothing in between.
function SocketLink:write(bytes)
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
    Net.closed(self)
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
    else
        Net.opened(link)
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
        handOver(link, Net.filter(link, "In", data))
    end
    handOver(link, Net.takeInjected(link))
    if err == "closed" and not link.isClosed then -- who got the data can have closed it
        dropped(link)
    end
end

function handOver(link, bytes)
    if #bytes > 0 and not link.isClosed then -- a plugin can have closed it
        link.isBetweenMessages = bytes:byte(-1) == 0
        link.owner.onData(link.owner.context, bytes)
    end
end

-- The other side left.
function dropped(link)
    handOver(link, link.held.In)
    link:close()
    link.owner.onClose(link.owner.context)
end

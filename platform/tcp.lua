-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A TCP connection that never waits: who has it looks at it once a frame.
Tcp = Object:extend()

local READ_SIZE = 65536 -- bytes, the most that Tcp:receive answers
local HOST_SIZE = 64 -- bytes of an address as text

local incoming = ffi.new("uint8_t[?]", READ_SIZE)

-- The address of a host, "93.184.215.14". This one waits: it is for the threads. Nil and why when
-- there is none.
function Tcp.resolve(host)
    local address = ffi.new("char[?]", HOST_SIZE)
    if Native.emu_resolve(host, address, HOST_SIZE) == 0 then
        return nil, ffi.string(Native.emu_error())
    end
    return ffi.string(address)
end

-- Starts to connect. `address` is one that Tcp.resolve answered.
function Tcp:new(address, port)
    self.handle = Native.emu_socket_new(address, port)
    if self.handle == nil then
        self.problem = ffi.string(Native.emu_error())
    end
end

-- "connecting", "open", or "failed" and why.
function Tcp:state()
    if self.problem then
        return "failed", self.problem
    end
    local state = Native.emu_socket_state(self.handle)
    if state < 0 then
        self.problem = ffi.string(Native.emu_error())
        return "failed", self.problem
    end
    return state == 0 and "connecting" or "open"
end

-- How many bytes the system took, nil when the connection was lost.
function Tcp:send(bytes)
    local count = Native.emu_socket_send(self.handle, bytes, #bytes)
    return count >= 0 and count or nil
end

-- What came, "" when nothing did. Nil when the other side left and there is nothing more.
function Tcp:receive()
    local count = Native.emu_socket_receive(self.handle, incoming, READ_SIZE)
    if count < 0 then
        return nil
    end
    return ffi.string(incoming, count)
end

function Tcp:close()
    if self.handle ~= nil then
        Native.emu_socket_free(self.handle)
        self.handle = nil
    end
end

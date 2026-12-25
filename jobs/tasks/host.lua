-- Copyright 2026 Elloramir.
-- All rights reserved.

-- What the thread of HostPool does: finds the address of a host, which
-- blocks (see jobs/worker.lua).
-- Reference: https://lunarmodules.github.io/luasocket/dns.html
socket = require("socket")

-- { host } -> { address } or { err }
function Tasks.resolve(task)
    local address, err = socket.dns.toip(task.host)
    return { address = address, err = err }
end

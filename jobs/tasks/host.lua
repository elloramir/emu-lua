-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What the thread of HostPool does: finds the address of a host, which
-- blocks (see jobs/worker.lua).
require("platform.tcp")

-- { host } -> { address } or { err }
function Tasks.resolve(task)
    local address, err = Tcp.resolve(task.host)
    return { address = address, err = err }
end

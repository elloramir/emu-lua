-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The groups of threads of the program. They are apart because they wait for different things: one
-- is limited by the processor, the others spend their lives waiting for a server.

local MAX_COMPUTE_THREADS = 7
local MAX_DOWNLOADS = 6 -- at the same time

-- leave one core to the main thread
local spareCores = love.system.getProcessorCount() - 1

-- Reads files and makes shapes: many tasks, most of them small.
ComputePool = JobPool({
    tasks = "jobs.tasks.compute",
    maxThreads = math.max(1, math.min(MAX_COMPUTE_THREADS, spareCores)),
})

-- Each thread is stuck until its server answers, however long that takes.
HttpPool = JobPool({ tasks = "jobs.tasks.http", maxThreads = MAX_DOWNLOADS })

-- The addresses of the hosts of sockets. Apart from HttpPool, or slow downloads would hold back the
-- connection to the game.
HostPool = JobPool({ tasks = "jobs.tasks.host", maxThreads = 1 })

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A group of worker threads and the tasks they are given. Each pool has its own threads and
-- channels, so one that waits for the network never holds back one that makes shapes. The pools of
-- the program are in jobs/pools.lua.
--
--   local pool = JobPool({ tasks = "jobs.tasks.compute", maxThreads = 4 })
--   pool:submit("shape", payload, onShape, context)
--
-- Making a pool starts nothing. A thread is created when a task comes, all the others are busy and
-- there is still room for one, and it lives until JobPool.shutdownAll.
-- References: https://love2d.org/wiki/Thread and https://love2d.org/wiki/Channel
JobPool = Object:extend()

local WORKER_SCRIPT = "jobs/worker.lua"

local pools = {} -- every pool made

local addThread, checkThreads

-- `options`:
--   tasks        module with the functions the threads can run, by kind (see jobs/worker.lua)
--   maxThreads   how many threads it can have
function JobPool:new(options)
    self.tasksModule = options.tasks
    self.maxThreads = options.maxThreads
    self.threads = {}

    self.requests = love.thread.newChannel()
    self.responses = love.thread.newChannel()

    self.lastId = 0
    self.pending = {} -- id -> { callback, context } of a task with no answer yet
    self.pendingCount = 0
    pools[#pools + 1] = self
end

-- Runs a task on a thread and calls callback(answer, context) on the main thread. The answer has
-- an `error` when the task failed.
function JobPool:submit(kind, payload, callback, context)
    self.lastId = self.lastId + 1
    self.pending[self.lastId] = { callback = callback, context = context }
    self.pendingCount = self.pendingCount + 1

    -- more to do than threads to do it
    if self.pendingCount > #self.threads and #self.threads < self.maxThreads then
        addThread(self)
    end

    -- what the thread gets: the payload with the id and the kind
    local message = { id = self.lastId, kind = kind }
    for key, value in pairs(payload) do
        message[key] = value
    end
    self.requests:push(message)
end

-- Calls back who asked for each task that the threads finished since the last time.
function JobPool:deliver()
    checkThreads(self)

    local answer = self.responses:pop()
    while answer do
        local task = self.pending[answer.id]
        self.pending[answer.id] = nil
        self.pendingCount = self.pendingCount - 1
        task.callback(answer, task.context)
        answer = self.responses:pop()
    end
end

function JobPool.deliverAll()
    for _, pool in ipairs(pools) do
        pool:deliver()
    end
end

-- Ends the threads of every pool. Waits for what they are doing; what was not started is dropped.
function JobPool.shutdownAll()
    -- one "quit" is enough: each thread puts it back for the next one
    for _, pool in ipairs(pools) do
        pool.requests:clear()
        pool.requests:push("quit")
    end

    for _, pool in ipairs(pools) do
        for _, thread in ipairs(pool.threads) do
            thread:wait()
        end
    end
    pools = {}
end

function addThread(pool)
    local thread = love.thread.newThread(WORKER_SCRIPT)
    thread:start(pool.tasksModule, pool.requests, pool.responses)
    pool.threads[#pool.threads + 1] = thread
end

-- A task that fails answers with an error; a thread that died is a bug nothing recovers from.
function checkThreads(pool)
    for _, thread in ipairs(pool.threads) do
        local problem = thread:getError()
        if problem then
            error("worker thread: " .. problem)
        end
    end
end

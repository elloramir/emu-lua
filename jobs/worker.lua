-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The script of every worker thread (started by jobs/jobpool.lua). Takes one task at a time from
-- the requests and pushes back its answer: what the function of its kind returned, with the id of
-- the task, or an `error`.
-- A thread has its own Lua state: it loads the module with the tasks of its pool, and that module
-- what the tasks need. Nothing that draws: the card is only of the main thread.
local tasksModule, requests, responses = ...

require("libs.classic")
require("platform.native")
require("platform.utf8")
require("platform.block")
require("platform.bytes")
require("platform.channel")

requests, responses = Channel(requests), Channel(responses)

-- What a task leaves behind is let go of at its end, once it is more than this: a thread that has
-- nothing to do would keep it, and there are many of them.
local MOST_GARBAGE = 4 * 1024 -- KB

-- kind of task -> function(task) that returns the answer; filled by the module of the pool
Tasks = {}
require(tasksModule)

local serve, answerTo

function serve()
    while true do
        local task = requests:wait()
        if task == "quit" then
            requests:push("quit") -- for the next thread
            return
        end

        local ok, answer = pcall(answerTo, task)
        if not ok then
            answer = { error = tostring(answer) }
        end
        answer.id = task.id
        responses:push(answer)
        task, answer = nil, nil
        if collectgarbage("count") > MOST_GARBAGE then
            collectgarbage()
        end
    end
end

function answerTo(task)
    local run = Tasks[task.kind]
    if not run then
        error("unknown task: " .. tostring(task.kind))
    end
    return run(task)
end

serve()

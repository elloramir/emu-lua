-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Work that takes more than a frame, written as if it did not.
--
-- A job is a coroutine on the main thread. It reads from top to bottom and gives the frame back
-- while it waits:
--   Jobs.run(work, done, context)         gets a few milliseconds a frame, then calls
--                                         done(result, context). When the work fails, the error
--                                         is printed and `done` is never called
-- Inside a job:
--   Jobs.pause()                          yields if the frame's time is over (only in a job)
--   Jobs.await(pool, kind, payload)       runs a task on a thread of a JobPool, returns its answer
--   Jobs.resumer(), Jobs.suspend()        the same for any API that takes a callback: give it the
--                                         resumer, then suspend
--
-- Who is not in a job gives the task a callback, with JobPool:submit.
-- Reference: https://www.lua.org/pil/9.html
Jobs = {}

-- Seconds of a frame the jobs can take.
local JOBS_BUDGET = 0.010

-- A job can be called: that is how a callback API answers it (see Jobs.resumer).
local JobCall = {}

local jobs = {}
local current -- the job being resumed

local resumeAll, resumeAt

function Jobs.run(work, done, context)
    jobs[#jobs + 1] = setmetatable({
        co = coroutine.create(work),
        done = done,
        context = context,
        deadline = 0,
        isBlocked = false, -- suspended until it is answered
        isAnswered = false,
        answer = nil,
    }, JobCall)
end

-- The callback that wakes the current job up. What it is called with is what Jobs.suspend returns.
function Jobs.resumer()
    assert(current and coroutine.running() == current.co, "not in a job")
    current.isAnswered = false
    return current
end

function Jobs.suspend()
    local job = current

    -- the callback may have been called before getting here
    if not job.isAnswered then
        job.isBlocked = true
        coroutine.yield()
    end

    local answer = job.answer
    job.answer = nil
    return unpack(answer, 1, answer.n)
end

function Jobs.await(pool, kind, payload)
    pool:submit(kind, payload, Jobs.resumer())
    local answer = Jobs.suspend() -- only this one: a pool also hands over a context
    return answer
end

-- Code that can run in a job or out of one calls this freely. The coroutine is checked because a
-- job can run coroutines of its own, and yielding one of those would not give the frame back.
function Jobs.pause()
    if not current or love.timer.getTime() < current.deadline then
        return
    end
    if coroutine.running() == current.co then
        coroutine.yield()
    end
end

function Jobs.update()
    -- answers first, so the jobs they wake up run in this same frame
    JobPool.deliverAll()
    resumeAll(love.timer.getTime() + JOBS_BUDGET)
end

function JobCall.__call(job, ...)
    job.answer = { n = select("#", ...), ... }
    job.isAnswered = true
    job.isBlocked = false
end

-- Resumes each job once, in order, until `deadline`.
function resumeAll(deadline)
    local i = 1
    while jobs[i] and love.timer.getTime() < deadline do
        local isStillThere = resumeAt(i, deadline)
        if isStillThere then
            i = i + 1
        end
    end
end

-- Resumes jobs[i] unless it waits for an answer. False when it left the list (finished or failed).
function resumeAt(i, deadline)
    local job = jobs[i]
    if job.isBlocked then
        return true
    end

    -- run it until it yields or ends
    job.deadline = deadline
    current = job
    local ok, result = coroutine.resume(job.co, job.context)
    current = nil

    if ok and coroutine.status(job.co) ~= "dead" then
        return true
    end

    -- it ended. The `done` of one that failed is never called: whoever waits for it is not told
    table.remove(jobs, i)
    if not ok then
        print("job failed: " .. tostring(result) .. "\n" .. debug.traceback(job.co))
    elseif job.done then
        job.done(result, job.context)
    end
    return false
end

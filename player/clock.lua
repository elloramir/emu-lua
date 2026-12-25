-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What runs after a time: the timers of a script (Timer, setTimeout, setInterval). They run
-- between frames, in the order they are due.
Clock = {}

local start = love.timer.getTime()
-- number -> { number, due, period, fn, context }: `due` and `period` are milliseconds, `period` nil
-- for only once
local entries = {}
local nextNumber = 1

local isSooner

-- Milliseconds since the player started.
function Clock.now()
    return math.floor((love.timer.getTime() - start) * 1000)
end

-- Calls fn(context) after `delay` milliseconds, and again each time it passes when `isRepeated`.
-- Answers the number Clock.cancel takes.
function Clock.after(delay, isRepeated, fn, context)
    local number = nextNumber
    nextNumber = nextNumber + 1
    local period = nil
    if isRepeated then
        period = math.max(1, delay)
    end
    entries[number] = {
        number = number, due = Clock.now() + delay, period = period, fn = fn, context = context,
    }
    return number
end

function Clock.cancel(number)
    entries[number] = nil
end

-- Runs what is due. Once a frame.
function Clock.update()
    local now, due = Clock.now(), nil
    for _, entry in pairs(entries) do
        if entry.due <= now then
            due = due or {}
            due[#due + 1] = entry
        end
    end
    if not due then
        return
    end

    table.sort(due, isSooner)
    for _, entry in ipairs(due) do
        -- one that ran before can have cancelled it
        if entries[entry.number] == entry then
            if entry.period then
                -- what was missed is not run many times over
                entry.due = math.max(entry.due + entry.period, now + 1)
            else
                entries[entry.number] = nil
            end
            entry.fn(entry.context)
        end
    end
end

-- Of two that are due together, the first that was asked for.
function isSooner(a, b)
    if a.due ~= b.due then
        return a.due < b.due
    end
    return a.number < b.number
end

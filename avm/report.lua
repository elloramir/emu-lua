-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What went wrong while scripts ran: what the player does not have yet, and the errors no script
-- caught. Each different one is printed once and counted, as a script fails the same way in every
-- frame.
-- For a program that tests the player: Report.summary gives them all, the most frequent first, and
-- with Report.isQuiet nothing is printed.
Report = {}

Report.isQuiet = false

local MAX_FRAMES = 6 -- lines of a trace that are printed

local counts = {} -- message -> times
local order = {} -- messages, in the order they first came

local count, isMoreFrequent, framesOf

-- Something of the player that a script asked for and is not here: "flash.display.Loader.unload".
function Report.missing(what)
    count("missing: " .. what)
end

-- An error that ended a script (what AVMRuntime.traced makes).
function Report.failure(problem)
    local value, trace = problem.value, problem.trace or ""
    local ok, message = pcall(AVMValues.text, value)
    message = ok and message or tostring(value)
    count("error: " .. message .. "\n" .. framesOf(trace), trace)
end

-- Anything else worth a line.
function Report.note(message)
    count(message)
end

function Report.summary()
    local lines = {}
    for _, message in ipairs(order) do
        lines[#lines + 1] = { count = counts[message], text = message }
    end
    table.sort(lines, isMoreFrequent)
    for i, line in ipairs(lines) do
        lines[i] = ("%6d  %s"):format(line.count, line.text)
    end
    return table.concat(lines, "\n")
end

-- Prints a message the first time. `details` is the whole trace, shown with EMU_TRACE set.
function count(message, details)
    if not counts[message] then
        counts[message] = 0
        order[#order + 1] = message
        if not Report.isQuiet then
            print(message)
            if details and os.getenv("EMU_TRACE") then
                print(details)
            end
        end
    end
    counts[message] = counts[message] + 1
end

function isMoreFrequent(a, b)
    return a.count > b.count
end

-- The first lines of a trace that are of scripts or of the player, without the machine's own.
function framesOf(trace)
    local lines = {}
    for line in trace:gmatch("[^\n]+") do
        local isMachine = line:find("avm/", 1, true) or line:find("stack traceback", 1, true)
            or line:find("[C]", 1, true)
        if not isMachine and #lines < MAX_FRAMES then
            lines[#lines + 1] = "        " .. line:gsub("^%s+", "")
        end
    end
    return table.concat(lines, "\n")
end

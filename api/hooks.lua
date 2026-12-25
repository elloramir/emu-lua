-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The places of the program where a plugin can come in, by name. Who has something to tell calls
--   if Hooks.fire("keyDown", key) then ... end
-- which is false when a plugin answered false: then what it was about does not happen, and the
-- hooks after that one are not told.
--
-- An error in a hook ends only that hook, and one that keeps failing is taken off. A hook never
-- runs inside itself: one that sends a packet when it sees a packet is not told of its own.
Hooks = {}

local MAX_FAILURES = 5 -- in a row, before a hook is taken off

-- Every name there is, with what its hooks get: another one is a mistake. The ones with a * can be
-- stopped. What gets a table can change it, and the movie has what is left there.
local NAMES = {
    "update", -- dt, in seconds: each frame of the window
    "tick", -- nothing: after each frame of the movie
    "movie", -- its object and its address: it started
    "unload", -- nothing: the plugin is about to end
    "draw", -- nothing: to draw over the movie, in its coordinates
    "gui", -- nothing: for the windows of Gui, or to draw in the pixels of the window

    "keyDown", "keyUp", -- the key, as LÖVE calls it. keyDown *
    "text", -- what was typed *
    "mouseDown", "mouseUp", -- x and y in the movie, and the button. mouseDown *
    "mouseMove", -- x, y *
    "mouseWheel", -- 1 for up, -1 for down *

    "connect", "disconnect", -- the SocketLink, with `host` and `port`
    "packetIn", "packetOut", -- { text, link, isInjected }: a message, see api/net.lua *
    "tcpIn", "tcpOut", -- { bytes, link }: any piece of what goes by *

    "request", -- { url, options, body }: an answer is given by filling `body` *
    "response", -- { url, code, body }
}

-- name -> its hooks, the first to run first. A list is never changed, but replaced: one that is
-- being run stays whole.
local lists = {}
for _, name in ipairs(NAMES) do
    lists[name] = {}
end

local removeFrom, onFailure, traced

-- `owner` is the Plugin it is of. The ones with the highest `priority` (0 when nil) run first, and
-- among equals the oldest.
function Hooks.add(name, fn, owner, priority)
    assert(lists[name], "there is no hook called " .. tostring(name))
    local hook = Hooks.new(fn, owner)
    hook.name = name
    hook.priority = priority or 0

    local list = { unpack(lists[name]) }
    local place = 1
    while list[place] and list[place].priority >= hook.priority do
        place = place + 1
    end
    table.insert(list, place, hook)
    lists[name] = list
    return hook
end

-- A function of a plugin to be run with Hooks.run, that waits for no name.
function Hooks.new(fn, owner)
    assert(type(fn) == "function", "a hook has to be a function")
    return {
        fn = fn,
        owner = owner,
        failures = 0, -- in a row
        isRunning = false,
        isOff = false, -- it was removed, and does not run any more
    }
end

function Hooks.remove(hook)
    hook.isOff = true
    if not hook.name then
        return
    end
    local list = {}
    for _, other in ipairs(lists[hook.name]) do
        if other ~= hook then
            list[#list + 1] = other
        end
    end
    lists[hook.name] = list
end

function Hooks.removeAll(owner)
    for name in pairs(lists) do
        removeFrom(name, owner)
    end
end

-- Whether somebody waits for `name`: for who has work to do before it can tell.
function Hooks.has(name)
    return lists[name][1] ~= nil
end

function Hooks.fire(name, ...)
    for _, hook in ipairs(lists[name]) do
        if Hooks.run(hook, ...) == false then
            return false
        end
    end
    return true
end

-- Tells only the hooks of one plugin.
function Hooks.fireTo(owner, name, ...)
    for _, hook in ipairs(lists[name]) do
        if hook.owner == owner then
            Hooks.run(hook, ...)
        end
    end
end

-- The same as Hooks.fire for the ones that draw: each finds the graphics as they are now, whatever
-- the one before it did, or did not finish.
function Hooks.paint(name)
    for _, hook in ipairs(lists[name]) do
        local depth = love.graphics.getStackDepth()
        love.graphics.push("all")
        Hooks.run(hook)
        while love.graphics.getStackDepth() > depth do
            love.graphics.pop()
        end
    end
end

-- Runs a hook. Answers what it did, nil when it failed.
function Hooks.run(hook, ...)
    if hook.isOff or hook.isRunning then
        return nil
    end
    hook.isRunning = true
    local ok, answer = xpcall(hook.fn, traced, ...)
    hook.isRunning = false
    if not ok then
        onFailure(hook, answer)
        return nil
    end
    hook.failures = 0
    return answer
end

-- Runs a function that is not a hook with the same care. Answers whether it finished, and what it
-- answered or the text of the error.
function Hooks.try(fn, ...)
    return xpcall(fn, traced, ...)
end

function removeFrom(name, owner)
    for _, hook in ipairs(lists[name]) do
        if hook.owner == owner then
            Hooks.remove(hook)
        end
    end
end

function onFailure(hook, problem)
    hook.owner:fail(problem)
    hook.failures = hook.failures + 1
    if hook.failures < MAX_FAILURES then
        return
    end
    Hooks.remove(hook)
    local name = hook.name or "a function"
    hook.owner:log(name .. " was taken off: it failed too many times in a row")
end

-- The text of an error, with the lines of the plugins that led to it.
function traced(problem)
    if getmetatable(problem) == AVMRuntime.THROWN then
        problem = AVMValues.text(problem.value)
    end
    local lines = { tostring(problem) }
    for line in debug.traceback("", 2):gmatch("[^\n]+") do
        if line:find(Plugins.FOLDER, 1, true) then
            lines[#lines + 1] = "    " .. line:gsub("^%s+", "")
        end
    end
    return table.concat(lines, "\n")
end

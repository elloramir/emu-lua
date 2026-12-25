-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- One mod that is running: what its init.lua finds as `mod`. All that it asks for here ends with
-- it: hooks, timers, patches, listeners and items of the menu.
--
-- Its files see the globals of the program, and what they define as global is only theirs.
Mod = Object:extend()

local MAIN, DATA = "init", "data.json"

local addTimer, runTimer, environmentOf, printOf, requireOf, callbackOf, runFile, pathOf, readData

-- `path` is its folder. See Mod:start.
function Mod:new(name, path)
    self.name = name
    self.path = path
    self.title = name -- what the menu shows: init.lua can give another
    self.problem = nil -- the text of its last error
    self.data = readData(path) -- a table for the mod to keep what it wants, see Mod:save
    self.items = {} -- of the menu: { text, hook }
    self.timers = {} -- { hook, at, period }
    self.patches = {}
    self.listeners = {} -- { object, type, callback }
    self.modules = {} -- name -> what the file answered, for `require`
    self.environment = environmentOf(self)
end

-- Runs its init.lua. Answers whether it finished: when not, nothing of it is left.
function Mod:start()
    local ok, problem = Hooks.try(runFile, self, MAIN)
    if not ok then
        self:fail(problem)
        self:release()
    end
    return ok
end

function Mod:stop()
    Hooks.fireTo(self, "unload")
    self:save()
    self:release()
end

-- Calls fn(...) when `event` happens: see api/hooks.lua for the events. Answers the hook, for
-- mod:off.
function Mod:on(event, fn, priority)
    return Hooks.add(event, fn, self, priority)
end

function Mod:off(hook)
    Hooks.remove(hook)
end

-- Calls fn() once, `seconds` from now. Answers the hook, for mod:off.
function Mod:after(seconds, fn)
    return addTimer(self, seconds, fn, nil)
end

-- Calls fn() every `seconds`, at most once a frame.
function Mod:every(seconds, fn)
    return addTimer(self, seconds, fn, seconds)
end

-- fn(original, this, ...) runs in the place of a method of the movie: see api/patches.lua.
function Mod:patch(className, method, fn)
    local patch = Patches.add(className, method, fn)
    self.patches[#self.patches + 1] = patch
    return patch
end

-- Calls fn(event) for the events `type` of an object of the movie, as its addEventListener.
function Mod:listen(object, type, fn)
    local callback = callbackOf(Hooks.new(fn, self))
    object:addEventListener(type, callback)
    table.insert(self.listeners, { object = object, type = type, callback = callback })
end

-- An item in the menu "Mods".
function Mod:menu(text, fn)
    table.insert(self.items, { text = text, hook = Hooks.new(fn, self) })
end

-- Keeps mod.data in the folder of the mod. It is also kept when the mod ends.
function Mod:save()
    local path = self.path .. "/" .. DATA
    if next(self.data) == nil and not love.filesystem.getInfo(path) then
        return
    end
    local ok, text = pcall(Json.encode, self.data)
    if not ok then
        self:fail("mod.data could not be kept: " .. text)
        return
    end
    love.filesystem.createDirectory(self.path)
    love.filesystem.write(path, text)
end

-- A line in the window of the mods, and in the terminal. `print` does the same.
function Mod:log(text)
    Mods.log(self.name .. ": " .. text)
end

-- An error of the mod. One that comes again right after itself is told once.
function Mod:fail(problem)
    if self.problem ~= problem then
        self.problem = problem
        self:log(problem)
    end
end

-- For mods.lua: runs the timers that are due.
function Mod:update()
    local now = love.timer.getTime()
    for _, timer in ipairs(self.timers) do -- one that is started meanwhile is not due yet
        if now >= timer.at then
            runTimer(timer, now)
        end
    end
    for i = #self.timers, 1, -1 do
        if self.timers[i].hook.isOff then
            table.remove(self.timers, i)
        end
    end
end

-- Takes out of the program all that is of the mod.
function Mod:release()
    Hooks.removeAll(self)
    for _, timer in ipairs(self.timers) do
        Hooks.remove(timer.hook)
    end
    for _, patch in ipairs(self.patches) do
        Patches.remove(patch)
    end
    for _, listener in ipairs(self.listeners) do
        listener.object:removeEventListener(listener.type, listener.callback)
    end
    self.timers, self.patches, self.listeners, self.items = {}, {}, {}, {}
end

-- `period` is nil for one that runs once.
function addTimer(mod, seconds, fn, period)
    local timer = {
        hook = Hooks.new(fn, mod),
        at = love.timer.getTime() + seconds,
        period = period,
    }
    table.insert(mod.timers, timer)
    return timer.hook
end

function runTimer(timer, now)
    Hooks.run(timer.hook)
    if timer.period then
        timer.at = now + timer.period
    else
        Hooks.remove(timer.hook)
    end
end

-- The globals of its files. The functions in it are made for each mod: they have to know whose
-- they are.
function environmentOf(mod)
    local environment = {
        mod = mod,
        print = printOf(mod),
        require = requireOf(mod),
    }
    return setmetatable(environment, { __index = _G })
end

function printOf(mod)
    return function(...)
        local words = {}
        for i = 1, select("#", ...) do
            words[i] = tostring((select(i, ...)))
        end
        mod:log(table.concat(words, " "))
    end
end

-- "parts.list" is parts/list.lua of the mod, or else a module of the program.
function requireOf(mod)
    return function(name)
        if not love.filesystem.getInfo(pathOf(mod, name)) then
            return require(name)
        end
        if mod.modules[name] == nil then
            mod.modules[name] = runFile(mod, name) or true
        end
        return mod.modules[name]
    end
end

function callbackOf(hook)
    return Game.callback(function(_, event)
        Hooks.run(hook, event)
    end)
end

function runFile(mod, name)
    local chunk, problem = love.filesystem.load(pathOf(mod, name))
    if not chunk then
        error(problem, 0)
    end
    return setfenv(chunk, mod.environment)()
end

function pathOf(mod, name)
    return mod.path .. "/" .. name:gsub("%.", "/") .. ".lua"
end

-- An empty table when nothing was kept, or when what was kept can not be read.
function readData(path)
    local text = love.filesystem.read(path .. "/" .. DATA)
    local ok, data = pcall(Json.decode, text or "{}")
    return ok and type(data) == "table" and data or {}
end

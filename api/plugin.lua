-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- One plugin that is running: what its init.lua finds as `plugin`. All that it asks for here ends
-- with it: hooks, timers, patches, listeners and items of the menu.
--
-- Its files see the globals of the program, and what they define as global is only theirs.
Plugin = Object:extend()

local MAIN, DATA = "init", "data.json"

local addTimer, runTimer, environmentOf, printOf, requireOf, callbackOf, runFile, pathOf, readData

-- `path` is its folder. See Plugin:start.
function Plugin:new(name, path)
    self.name = name
    self.path = path
    self.title = name -- what the menu shows: init.lua can give another
    self.problem = nil -- the text of its last error
    self.data = readData(path) -- a table for the plugin to keep what it wants, see Plugin:save
    self.items = {} -- of the menu: { text, hook }
    self.timers = {} -- { hook, at, period }
    self.patches = {}
    self.listeners = {} -- { object, type, callback }
    self.modules = {} -- name -> what the file answered, for `require`
    self.environment = environmentOf(self)
end

-- Runs its init.lua. Answers whether it finished: when not, nothing of it is left.
function Plugin:start()
    local ok, problem = Hooks.try(runFile, self, MAIN)
    if not ok then
        self:fail(problem)
        self:release()
    end
    return ok
end

function Plugin:stop()
    Hooks.fireTo(self, "unload")
    self:save()
    self:release()
end

-- Calls fn(...) when `event` happens: see api/hooks.lua for the events. Answers the hook, for
-- plugin:off.
function Plugin:on(event, fn, priority)
    return Hooks.add(event, fn, self, priority)
end

function Plugin:off(hook)
    Hooks.remove(hook)
end

-- Calls fn() once, `seconds` from now. Answers the hook, for plugin:off.
function Plugin:after(seconds, fn)
    return addTimer(self, seconds, fn, nil)
end

-- Calls fn() every `seconds`, at most once a frame.
function Plugin:every(seconds, fn)
    return addTimer(self, seconds, fn, seconds)
end

-- fn(original, this, ...) runs in the place of a method of the movie: see api/patches.lua.
function Plugin:patch(className, method, fn)
    local patch = Patches.add(className, method, fn)
    self.patches[#self.patches + 1] = patch
    return patch
end

-- Calls fn(event) for the events `type` of an object of the movie, as its addEventListener.
function Plugin:listen(object, type, fn)
    local callback = callbackOf(Hooks.new(fn, self))
    object:addEventListener(type, callback)
    table.insert(self.listeners, { object = object, type = type, callback = callback })
end

-- An item in the menu "Plugins".
function Plugin:menu(text, fn)
    table.insert(self.items, { text = text, hook = Hooks.new(fn, self) })
end

-- Keeps plugin.data in the folder of the plugin. It is also kept when the plugin ends.
function Plugin:save()
    local path = self.path .. "/" .. DATA
    if next(self.data) == nil and not love.filesystem.getInfo(path) then
        return
    end
    local ok, text = pcall(Json.encode, self.data)
    if not ok then
        self:fail("plugin.data could not be kept: " .. text)
        return
    end
    love.filesystem.createDirectory(self.path)
    love.filesystem.write(path, text)
end

-- A line in the window of the plugins, and in the terminal. `print` does the same.
function Plugin:log(text)
    Plugins.log(self.name .. ": " .. text)
end

-- An error of the plugin. One that comes again right after itself is told once.
function Plugin:fail(problem)
    if self.problem ~= problem then
        self.problem = problem
        self:log(problem)
    end
end

-- For plugins.lua: runs the timers that are due.
function Plugin:update()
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

-- Takes out of the program all that is of the plugin.
function Plugin:release()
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
function addTimer(plugin, seconds, fn, period)
    local timer = {
        hook = Hooks.new(fn, plugin),
        at = love.timer.getTime() + seconds,
        period = period,
    }
    table.insert(plugin.timers, timer)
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

-- The globals of its files. The functions in it are made for each plugin: they have to know whose
-- they are.
function environmentOf(plugin)
    local environment = {
        plugin = plugin,
        print = printOf(plugin),
        require = requireOf(plugin),
    }
    return setmetatable(environment, { __index = _G })
end

function printOf(plugin)
    return function(...)
        local words = {}
        for i = 1, select("#", ...) do
            words[i] = tostring((select(i, ...)))
        end
        plugin:log(table.concat(words, " "))
    end
end

-- "parts.list" is parts/list.lua of the plugin, or else a module of the program.
function requireOf(plugin)
    return function(name)
        if not love.filesystem.getInfo(pathOf(plugin, name)) then
            return require(name)
        end
        if plugin.modules[name] == nil then
            plugin.modules[name] = runFile(plugin, name) or true
        end
        return plugin.modules[name]
    end
end

function callbackOf(hook)
    return Game.callback(function(_, event)
        Hooks.run(hook, event)
    end)
end

function runFile(plugin, name)
    local chunk, problem = love.filesystem.load(pathOf(plugin, name))
    if not chunk then
        error(problem, 0)
    end
    return setfenv(chunk, plugin.environment)()
end

function pathOf(plugin, name)
    return plugin.path .. "/" .. name:gsub("%.", "/") .. ".lua"
end

-- An empty table when nothing was kept, or when what was kept can not be read.
function readData(path)
    local text = love.filesystem.read(path .. "/" .. DATA)
    local ok, data = pcall(Json.decode, text or "{}")
    return ok and type(data) == "table" and data or {}
end

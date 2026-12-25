-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The plugins there are: every folder of plugins/ with an init.lua, in the save directory of the
-- user or in this one, that brings some. With the same name, the one of the user counts.
-- Settings.plugins has the ones that are on and off; a new one is on.
--
-- A plugin is a program: it can do all that this one can, with the files of the user too.
-- Reference: https://love2d.org/wiki/love.filesystem
Plugins = {}

Plugins.FOLDER = "plugins/"
Plugins.lines = {} -- what they wrote, the last line last

local MAX_LINES = 500

local running = {} -- name -> Plugin, of the ones that are on. One that failed to start is here too
local order = {} -- the same as a list, by name. It is never changed, but replaced

local start, stop, listAgain, isBefore

-- Starts the ones that are on.
function Plugins.load()
    love.filesystem.createDirectory(Plugins.FOLDER)
    for _, name in ipairs(Plugins.names()) do
        if Plugins.isOn(name) then
            start(name)
        end
    end
end

-- Ends them all, the last one first.
function Plugins.unload()
    local list = order
    for i = #list, 1, -1 do
        stop(list[i].name)
    end
end

-- Reads every file again, with the plugins that are new.
function Plugins.reload()
    Plugins.unload()
    Plugins.load()
end

-- Once a frame, before the movie.
function Plugins.update(dt)
    for _, plugin in ipairs(order) do
        plugin:update()
    end
    Hooks.fire("update", dt)
end

-- The names of all there are, on or off.
function Plugins.names()
    local names = {}
    for _, name in ipairs(love.filesystem.getDirectoryItems(Plugins.FOLDER)) do
        if love.filesystem.getInfo(Plugins.FOLDER .. name .. "/init.lua", "file") then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    return names
end

-- The ones that are running, by name.
function Plugins.list()
    return order
end

-- The Plugin that is running with a name, nil for none. One plugin can use what another put in its
-- own.
function Plugins.get(name)
    return running[name]
end

function Plugins.isOn(name)
    return Settings.plugins[name] ~= false
end

function Plugins.turn(name, isOn)
    Settings.plugins[name] = isOn
    Settings.save()
    stop(name)
    if isOn then
        start(name)
    end
end

-- Each line of `text` goes to the list and to the terminal.
function Plugins.log(text)
    for line in text:gmatch("[^\n]+") do
        print(line)
        Plugins.lines[#Plugins.lines + 1] = Net.printable(line)
    end
    while #Plugins.lines > MAX_LINES do
        table.remove(Plugins.lines, 1)
    end
end

-- Shows the folder of the user in the file manager.
function Plugins.openFolder()
    love.system.openURL("file://" .. love.filesystem.getSaveDirectory() .. "/" .. Plugins.FOLDER)
end

function start(name)
    local plugin = Plugin(name, Plugins.FOLDER .. name)
    running[name] = plugin
    listAgain()
    plugin:start()
end

function stop(name)
    if running[name] then
        running[name]:stop()
        running[name] = nil
        listAgain()
    end
end

function listAgain()
    order = {}
    for _, plugin in pairs(running) do
        order[#order + 1] = plugin
    end
    table.sort(order, isBefore)
end

function isBefore(a, b)
    return a.name < b.name
end

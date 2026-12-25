-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The mods there are: every folder of shared/mod/ with an init.lua, in the save directory of the
-- user or in this one, that brings some. With the same name, the one of the user counts.
-- Settings.mods has the ones that are on and off; a new one is on.
--
-- A mod is a program: it can do all that this one can, with the files of the user too.
-- Reference: https://love2d.org/wiki/love.filesystem
Mods = {}

Mods.FOLDER = "shared/mod/"
Mods.lines = {} -- what they wrote, the last line last

local MAX_LINES = 500

local running = {} -- name -> Mod, of the ones that are on. One that failed to start is here too
local order = {} -- the same as a list, by name. It is never changed, but replaced

local start, stop, listAgain, isBefore

-- Starts the ones that are on.
function Mods.load()
    love.filesystem.createDirectory(Mods.FOLDER)
    for _, name in ipairs(Mods.names()) do
        if Mods.isOn(name) then
            start(name)
        end
    end
end

-- Ends them all, the last one first.
function Mods.unload()
    local list = order
    for i = #list, 1, -1 do
        stop(list[i].name)
    end
end

-- Reads every file again, with the mods that are new.
function Mods.reload()
    Mods.unload()
    Mods.load()
end

-- Once a frame, before the movie.
function Mods.update(dt)
    for _, mod in ipairs(order) do
        mod:update()
    end
    Hooks.fire("update", dt)
end

-- The names of all there are, on or off.
function Mods.names()
    local names = {}
    for _, name in ipairs(love.filesystem.getDirectoryItems(Mods.FOLDER)) do
        if love.filesystem.getInfo(Mods.FOLDER .. name .. "/init.lua", "file") then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    return names
end

-- The ones that are running, by name.
function Mods.list()
    return order
end

-- The Mod that is running with a name, nil for none. One mod can use what another put in its own.
function Mods.get(name)
    return running[name]
end

function Mods.isOn(name)
    return Settings.mods[name] ~= false
end

function Mods.turn(name, isOn)
    Settings.mods[name] = isOn
    Settings.save()
    stop(name)
    if isOn then
        start(name)
    end
end

-- Each line of `text` goes to the list and to the terminal.
function Mods.log(text)
    for line in text:gmatch("[^\n]+") do
        print(line)
        Mods.lines[#Mods.lines + 1] = Net.printable(line)
    end
    while #Mods.lines > MAX_LINES do
        table.remove(Mods.lines, 1)
    end
end

-- Shows the folder of the user in the file manager.
function Mods.openFolder()
    love.system.openURL("file://" .. love.filesystem.getSaveDirectory() .. "/" .. Mods.FOLDER)
end

function start(name)
    local mod = Mod(name, Mods.FOLDER .. name)
    running[name] = mod
    listAgain()
    mod:start()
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
    for _, mod in pairs(running) do
        order[#order + 1] = mod
    end
    table.sort(order, isBefore)
end

function isBefore(a, b)
    return a.name < b.name
end

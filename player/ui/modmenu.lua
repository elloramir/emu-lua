-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The menu "Mods" of the bar and its window, over api/mods.lua. player/ui/appmenu.lua draws them
-- with its own.
ModMenu = {}

local WIDTH = 520
local LOG_ROWS = 10
local ITEMS = { "Manage mods...", "Reload mods" }

local isOpen = false

local mainWindow, modLine, allItems

-- In the bar.
function ModMenu.menu()
    local items = allItems()
    local texts = { unpack(ITEMS) }
    for _, item in ipairs(items) do
        texts[#texts + 1] = item.text
    end
    if not Gui.beginMenu("Mods", texts) then
        return
    end
    if Gui.menuItem(ITEMS[1]) then
        isOpen = true
    end
    if Gui.menuItem(ITEMS[2], "F6") then
        Mods.reload()
    end
    for _, item in ipairs(items) do
        if Gui.menuItem(item.text) then
            Hooks.run(item.hook)
        end
    end
    Gui.endMenu()
end

-- The windows: the ones of the mods, and this one in front.
function ModMenu.windows()
    Hooks.paint("gui")
    if isOpen then
        mainWindow()
    end
end

function mainWindow()
    isOpen = Gui.beginWindow("Mods", WIDTH)
    local names = Mods.names()
    if #names == 0 then
        Gui.label("There are none. Each one is a folder with an init.lua.", true)
    end
    for _, name in ipairs(names) do
        modLine(name)
    end
    if Gui.button("Reload mods") then
        Mods.reload()
    end
    if Gui.button("Open their folder") then
        Mods.openFolder()
    end
    Gui.label("A mod is a program: it can read your files. Only use the ones you trust.", true)

    Gui.separator("What they wrote")
    Gui.list("log", Mods.lines, LOG_ROWS)
    Gui.endWindow()
end

function modLine(name)
    local mod = Mods.get(name)
    local text = mod and mod.title or name
    if mod and mod.problem then
        text = text .. " (failed, see below)"
    end
    local isOn, hasChanged = Gui.checkbox(text, Mods.isOn(name))
    if hasChanged then
        Mods.turn(name, isOn)
    end
end

-- What the mods added, in their order.
function allItems()
    local items = {}
    for _, mod in ipairs(Mods.list()) do
        for _, item in ipairs(mod.items) do
            items[#items + 1] = item
        end
    end
    return items
end

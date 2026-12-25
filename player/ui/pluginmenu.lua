-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The menu "Plugins" of the bar and its window, over api/plugins.lua. player/ui/appmenu.lua draws
-- them with its own.
PluginMenu = {}

local WIDTH = 520
local LOG_ROWS = 10
local ITEMS = { "Manage plugins...", "Reload plugins" }

local isOpen = false

local mainWindow, pluginLine, allItems

-- In the bar.
function PluginMenu.menu()
    local items = allItems()
    local texts = { unpack(ITEMS) }
    for _, item in ipairs(items) do
        texts[#texts + 1] = item.text
    end
    if not Gui.beginMenu("Plugins", texts) then
        return
    end
    if Gui.menuItem(ITEMS[1]) then
        isOpen = true
    end
    if Gui.menuItem(ITEMS[2], "F6") then
        Plugins.reload()
    end
    for _, item in ipairs(items) do
        if Gui.menuItem(item.text) then
            Hooks.run(item.hook)
        end
    end
    Gui.endMenu()
end

-- The windows: the ones of the plugins, and this one in front.
function PluginMenu.windows()
    Hooks.paint("gui")
    if isOpen then
        mainWindow()
    end
end

function mainWindow()
    isOpen = Gui.beginWindow("Plugins", WIDTH)
    local names = Plugins.names()
    if #names == 0 then
        Gui.label("There are none. Each one is a folder with an init.lua.", true)
    end
    for _, name in ipairs(names) do
        pluginLine(name)
    end
    if Gui.button("Reload plugins") then
        Plugins.reload()
    end
    if Gui.button("Open their folder") then
        Plugins.openFolder()
    end
    Gui.label("A plugin is a program: it can read your files. Only use the ones you trust.", true)

    Gui.separator("What they wrote")
    Gui.list("log", Plugins.lines, LOG_ROWS)
    Gui.endWindow()
end

function pluginLine(name)
    local plugin = Plugins.get(name)
    local text = plugin and plugin.title or name
    if plugin and plugin.problem then
        text = text .. " (failed, see below)"
    end
    local isOn, hasChanged = Gui.checkbox(text, Plugins.isOn(name))
    if hasChanged then
        Plugins.turn(name, isOn)
    end
end

-- What the plugins added, in their order.
function allItems()
    local items = {}
    for _, plugin in ipairs(Plugins.list()) do
        for _, item in ipairs(plugin.items) do
            items[#items + 1] = item
        end
    end
    return items
end

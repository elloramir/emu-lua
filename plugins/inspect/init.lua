-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Shows what an object of the movie is, where it is, and what is above and in it: the one under
-- the mouse, or one that was picked. Works while its window is open.
plugin.title = "Inspect"

local WIDTH = 360
local ROWS = 5 -- of each list
local MAX_CHILDREN = 200 -- that are listed
local PERIOD = 0.25 -- seconds between two looks at the lists
local COLOR = { 0.3, 1, 0.5 }

local picked = nil -- the object that was chosen, nil to follow the mouse
local isPicking = false -- the next click chooses one, and the movie does not get it
local showsBox = true

-- each list as objects, and as the lines that tell them
local parents, parentLines = {}, {}
local children, childLines = {}, {}

local onMenu, onMouseDown, onDraw, onGui, refresh
local current, pick, choices, details, lists, describe

if plugin.data.isOpen == nil then
    plugin.data.isOpen = true
end

function onMenu()
    plugin.data.isOpen = not plugin.data.isOpen
end

function onMouseDown(_, _, button)
    if not isPicking or not plugin.data.isOpen or button ~= 1 then
        return true
    end
    pick(Game.underMouse())
    isPicking = false
    return false
end

function onDraw()
    local object = current()
    if not object or not showsBox or not plugin.data.isOpen then
        return
    end
    local box = object:getBounds(Game.stage())
    love.graphics.setColor(COLOR)
    love.graphics.rectangle("line", box.x, box.y, box.width, box.height)
    love.graphics.print(describe(object), box.x, math.max(0, box.y - 16))
end

function onGui()
    if not plugin.data.isOpen then
        return
    end
    plugin.data.isOpen = Gui.beginWindow("Inspect", WIDTH)
    choices()
    local object = current()
    if object then
        details(object)
        lists()
    else
        Gui.label("Nothing under the mouse", true)
    end
    Gui.endWindow()
end

-- What is above the object and what is in it.
function refresh()
    parents, parentLines = {}, {}
    children, childLines = {}, {}
    local object = current()
    if not object or not plugin.data.isOpen then
        return
    end

    local parent = object.parent
    while parent ~= Game.NULL and parent ~= Game.stage() do
        table.insert(parents, parent)
        table.insert(parentLines, describe(parent))
        parent = parent.parent
    end

    for i = 0, math.min(object.numChildren or 0, MAX_CHILDREN) - 1 do
        local child = object:getChildAt(i)
        table.insert(children, child)
        table.insert(childLines, describe(child))
    end
end

-- The object that is shown, nil for none.
function current()
    if picked and picked.stage == Game.NULL then
        picked = nil -- the movie took it away
    end
    local object = picked or Game.underMouse()
    if not object or object == Game.stage() then
        return nil
    end
    return object
end

function pick(object)
    picked = object
    if object == Game.stage() then
        picked = nil
    end
    refresh()
end

function choices()
    isPicking = Gui.checkbox("Pick with the next click", isPicking)
    showsBox = Gui.checkbox("Show the box", showsBox)
    if Gui.button(picked and "Follow the mouse again" or "Following the mouse") then
        pick(nil)
    end
end

function details(object)
    Gui.separator(describe(object))
    local place = "x %.1f   y %.1f   width %.1f   height %.1f"
    Gui.label(place:format(object.x, object.y, object.width, object.height))
    local look = "scale %.2f, %.2f   rotation %.0f   alpha %.2f"
    Gui.label(look:format(object.scaleX, object.scaleY, object.rotation, object.alpha))
    local isVisible, hasChanged = Gui.checkbox("Visible", object.visible)
    if hasChanged then
        picked = object -- hidden, it is no longer under the mouse
        object.visible = isVisible
    end
end

-- A click in one of them goes to that object.
function lists()
    Gui.separator("Above it")
    local above = Gui.list("inspect.parents", parentLines, ROWS)
    Gui.separator("In it")
    local inside = Gui.list("inspect.children", childLines, ROWS)
    if above then
        pick(parents[above])
    elseif inside then
        pick(children[inside])
    end
end

-- "game.Avatar  hero"
function describe(object)
    local name = AVMValues.text(object.name)
    return Game.classOf(object) .. "  " .. Net.printable(name)
end

plugin:menu("Inspect", onMenu)
plugin:on("mouseDown", onMouseDown)
plugin:on("draw", onDraw)
plugin:on("gui", onGui)
plugin:every(PERIOD, refresh)

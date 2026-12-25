-- Copyright 2026 Elloramir.
-- All rights reserved.

-- The mouse on the stage: where it is, what is under it, what it drags, and the cursor. Scripts
-- read it as mouseX, startDrag and Mouse.cursor. player/input/input.lua says when it moves.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/events/MouseEvent.html
Pointer = {
    x = 0, y = 0, -- in the pixels of the stage
    pressed = nil, -- the node the button went down on, nil while it is up
    cursor = nil, -- the one a script chose, a name of flash.ui.MouseCursor; nil for the usual
}

local over = nil -- the node under the pointer
local rolled = {} -- the nodes the pointer is in: `over` and all above it, as a list and as a set
local dragged = nil -- { node, dx, dy, bounds }

local cursors = {} -- name of LÖVE -> Cursor
local shownCursor = nil -- its name

local hitIn, hitChild, roll, buttonStateOver, mouseFields, cursorOver, isClickable

-- Goes to a point of the stage, and takes what is being dragged along.
function Pointer.moveTo(x, y)
    Pointer.x, Pointer.y = x, y
    if not dragged or not dragged.node.parent then
        return
    end
    x, y = dragged.node.parent:globalToLocal(x, y)
    x, y = x + dragged.dx, y + dragged.dy
    local box = dragged.bounds
    if box then
        x = math.max(box.x, math.min(x, box.x + box.width))
        y = math.max(box.y, math.min(y, box.y + box.height))
    end
    dragged.node:setPosition(x, y)
end

-- `bounds` is { x, y, width, height } in the coordinates of the parent of `node`, nil for no limit.
-- One that is not centered keeps its distance to the pointer.
function Pointer.startDrag(node, isCentered, bounds)
    local x, y = node.parent:globalToLocal(Pointer.x, Pointer.y)
    dragged = { node = node, bounds = bounds, dx = 0, dy = 0 }
    if not isCentered then
        dragged.dx, dragged.dy = node.matrix.tx - x, node.matrix.ty - y
    end
end

function Pointer.stopDrag()
    dragged = nil
end

-- What the pointer is on; the stage when it is on nothing.
function Pointer.target(stage)
    return hitIn(stage, Pointer.x, Pointer.y) or stage
end

-- Says that the pointer is on `node`, for the buttons and the scripts to know when it changes.
function Pointer.enter(node)
    if node == over then
        return
    end
    if over then
        Pointer.setButton(over, SwfButton.UP)
        Pointer.fire(over, "mouseOut")
    end
    over = node
    Pointer.setButton(node, buttonStateOver(node))
    Pointer.fire(node, "mouseOver")
    roll(node)
end

-- `state` is one of SwfButton. Does nothing for a node that is no button.
function Pointer.setButton(node, state)
    if node and node.kind == "button" and node.enabled ~= false then
        node:setState(state)
    end
end

-- Dispatches a MouseEvent to `node`. `delta` is only of the wheel.
function Pointer.fire(node, type, delta)
    Events.fireAtNode(node, "MouseEvent", type, mouseFields(node, delta))
end

-- Shows the cursor for `node`.
function Pointer.showCursor(node)
    local name = cursorOver(node)
    if name ~= shownCursor and love.mouse.isCursorSupported() then
        shownCursor = name
        cursors[name] = cursors[name] or love.mouse.getSystemCursor(name)
        love.mouse.setCursor(cursors[name])
    end
end

-- What is at a point of the stage in `node`, by the rules of the player: from the front; a shape
-- counts for what holds it, and who has mouseEnabled off lets the mouse through to what is behind.
-- Nil for nothing.
function hitIn(node, x, y)
    local isEnabled = node.mouseEnabled ~= false
    -- a container that keeps its children to itself answers for them, or lets through
    if node.mouseChildren == false then
        return isEnabled and node:hitTestPoint(x, y, true) and node or nil
    end

    local children = node.children
    for i = #children, 1, -1 do
        local child = children[i]
        if child.visible and not child.clipDepth and child:hitTestPoint(x, y, true) then
            local found = hitChild(node, isEnabled, child, x, y)
            if found then
                return found
            end
        end
    end

    -- what the scripts drew in it is behind the children
    if isEnabled and node.graphics and node.graphics:contains(node:globalToLocal(x, y)) then
        return node
    end
    return nil
end

-- Who answers for a child of `node` that is at the point, nil when it lets the mouse through.
function hitChild(node, isEnabled, child, x, y)
    if child.kind == "button" or child.kind == "text" then
        return child.mouseEnabled ~= false and child or nil
    elseif child.children then
        return hitIn(child, x, y)
    end
    return isEnabled and node or nil
end

-- `rollOver` and `rollOut` go to each node the pointer came in or left, and do not bubble.
function roll(node)
    local inside = {}
    while node do
        inside[#inside + 1] = node
        inside[node] = true
        node = node.parent
    end
    local before = rolled
    rolled = inside

    -- out from the deepest, in from the top
    for i = 1, #before do
        local old = before[i]
        if not inside[old] and old.script then
            Events.fire(old.script, "MouseEvent", "rollOut", false, mouseFields(old))
        end
    end
    for i = #inside, 1, -1 do
        local new = inside[i]
        if not before[new] and new.script then
            Events.fire(new.script, "MouseEvent", "rollOver", false, mouseFields(new))
        end
    end
end

-- While the button is held, only what it was pressed on answers to the pointer.
function buttonStateOver(node)
    if not Pointer.pressed then
        return SwfButton.OVER
    elseif node == Pointer.pressed then
        return SwfButton.DOWN
    end
    return SwfButton.UP
end

function mouseFields(node, delta)
    local localX, localY = node:globalToLocal(Pointer.x, Pointer.y)
    return Modifiers.addTo({
        stageX = Pointer.x, stageY = Pointer.y, localX = localX, localY = localY,
        delta = delta,
        buttonDown = Pointer.pressed ~= nil,
    })
end

-- The name LÖVE has for the cursor over `node`. What a script chose comes first; "auto" and "arrow"
-- are the usual ones.
function cursorOver(node)
    if Pointer.cursor == "hand" or Pointer.cursor == "button" then
        return "hand"
    elseif Pointer.cursor == "ibeam" then
        return "ibeam"
    elseif TextEditing.isInput(node) then
        return "ibeam"
    end
    while node do
        if isClickable(node) then
            return "hand"
        end
        node = node.parent
    end
    return "arrow"
end

function isClickable(node)
    local isButton = node.kind == "button" and node.enabled ~= false
    return (isButton or node.buttonMode) and node.useHandCursor ~= false
end

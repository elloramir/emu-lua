-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The mouse on the stage: where it is, what is under it, what it drags, and the cursor. Scripts
-- read it as mouseX, startDrag and Mouse.cursor. player/input/input.lua says when it moves.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/events/MouseEvent.html
Pointer = {
    x = 0, y = 0, -- in the pixels of the stage
    pressed = nil, -- the node the button went down on, nil while it is up
    cursor = nil, -- the one a script chose, a name of flash.ui.MouseCursor; nil for the usual
}

-- The kinds of nodes that are an InteractiveObject.
local INTERACTIVE = {
    container = true, clip = true, button = true, text = true, loader = true, stage = true,
}
local THROUGH = {} -- see `pick`

local over = nil -- the node under the pointer
local rolled = {} -- the nodes the pointer is in: `over` and all above it, as a list and as a set
local dragged = nil -- { node, dx, dy, bounds }

local cursors = {} -- name of LÖVE -> Cursor
local shownCursor = nil -- its name

local pick, pickChild, isReached, roll, buttonStateOver, mouseFields, cursorOver, isClickable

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
    local found = pick(stage, Pointer.x, Pointer.y)
    return found and found ~= THROUGH and found or stage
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

-- What is at x, y of the coordinates of `node`, by the rules of the player. Nil when there is
-- nothing, and THROUGH when what is there does not want the mouse: the first one above it that does
-- answers, but only after everything that is behind had its chance.
-- Reference: mouse_pick_avm2 of
-- https://github.com/ruffle-rs/ruffle/blob/master/core/src/display_object/movie_clip.rs
function pick(node, x, y)
    local rect = node.scrollRect
    if rect then
        if x < 0 or y < 0 or x > rect.width or y > rect.height then
            return nil
        end
        x, y = x + rect.x, y + rect.y
    end

    local isEnabled = node.mouseEnabled ~= false
    if not node.children or node.kind == "button" then
        if not node:contains(x, y) then
            return nil
        end
        return isEnabled and node or THROUGH
    end
    if not node:canContain(x, y) then
        return nil
    end

    local found = pickChild(node, x, y)
    if not found and node.graphics and node.graphics:contains(x, y) then
        found = THROUGH
    end
    if not found then
        return nil
    end
    -- one that keeps its children to itself answers for them, and the root of a file never answers
    if found == THROUGH or node.mouseChildren == false or found.isRoot then
        return isEnabled and node or THROUGH
    end
    return found
end

-- The children that can take the mouse come first, and only then the shapes and pictures, even
-- those in front: a picture over a whole map does not keep the clicks from it.
function pickChild(node, x, y)
    local children = node.children
    local found = nil
    for i = #children, 1, -1 do
        local child = children[i]
        if INTERACTIVE[child.kind] and isReached(child, children) then
            local childX, childY = child:fromParent(x, y)
            local hit = childX and pick(child, childX, childY) or nil
            if hit and hit ~= THROUGH then
                return hit
            end
            found = found or hit
        end
    end
    if found then
        return found
    end

    for i = #children, 1, -1 do
        local child = children[i]
        if not INTERACTIVE[child.kind] and isReached(child, children) then
            local childX, childY = child:fromParent(x, y)
            if childX and child:contains(childX, childY) then
                return THROUGH
            end
        end
    end
    return nil
end

-- Whether the pointer can touch `child`: it shows, it is no mask, and no mask hides it there.
function isReached(child, siblings)
    if not child.visible or child.clipDepth or child.maskee then
        return false
    end
    if child.mask and not child.mask:hitTestPoint(Pointer.x, Pointer.y, true) then
        return false
    end
    -- the masks of the timeline
    for i = 1, #siblings do
        local mask = siblings[i]
        if mask.clipDepth and child.depth > mask.depth and child.depth <= mask.clipDepth
            and not mask:hitTestPoint(Pointer.x, Pointer.y, true) then
            return false
        end
    end
    return true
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

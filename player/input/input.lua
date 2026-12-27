-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- From the mouse and keys of the window to the events of the movie. main.lua calls it with what
-- the window says, in the pixels of the window; it asks the others of player/input/ what each thing
-- means and says it to the scripts, in the order of the player. The right button is not read.
Input = {}

local WHEEL_DELTA = 3 -- lines that a notch of the wheel is, as the player says them

-- Where the mouse went since the last frame, nil when it stood still. A mouse can move many times
-- in a frame, and to find what is under it takes time: only the last place counts.
local moved = nil -- { stage, x, y }

local applyMove, tellKey, focusNextField

-- Once a frame, before the movie plays.
function Input.update(dt)
    applyMove()
    local node = Focus.current
    if TextEditing.isInput(node) then
        TextEditing.blink(node, dt)
    end
end

function Input.mouseMoved(stage, x, y)
    moved = { stage = stage, x = x, y = y }
end

-- Tells the movie that the mouse moved, if it did. Before a button or the wheel too: what is under
-- it has to know that the mouse came before it is pressed.
function applyMove()
    if not moved then
        return
    end
    local stage = moved.stage
    Pointer.moveTo(stage:fromWindow(moved.x, moved.y))
    moved = nil
    local pressed = Pointer.pressed
    if TextEditing.isField(pressed) and pressed.isSelectable then
        TextEditing.dragTo(pressed, Pointer.x, Pointer.y)
    end

    local node = Pointer.target(stage)
    Pointer.enter(node)
    Pointer.showCursor(node)
    Pointer.fire(node, "mouseMove")
end

function Input.mousePressed(stage, x, y)
    applyMove()
    Pointer.x, Pointer.y = stage:fromWindow(x, y)
    local node = Pointer.target(stage)
    Pointer.pressed = node
    Focus.set(node)
    if TextEditing.isField(node) then
        TextEditing.pressAt(node, Pointer.x, Pointer.y, Modifiers.isShift())
    end
    Pointer.setButton(node, SwfButton.DOWN)
    Pointer.fire(node, "mouseDown")
end

-- `presses` is how many times in a row the button was clicked.
function Input.mouseReleased(stage, x, y, presses)
    applyMove()
    Pointer.x, Pointer.y = stage:fromWindow(x, y)
    local pressed = Pointer.pressed
    Pointer.pressed = nil -- the events say that the button is up

    local node = Pointer.target(stage)
    Pointer.setButton(pressed, node == pressed and SwfButton.OVER or SwfButton.UP)
    Pointer.fire(node, "mouseUp")
    if node == pressed then
        -- in place of the second click, for who asked for it
        local isDouble = presses and presses % 2 == 0 and node.doubleClickEnabled
        Pointer.fire(node, isDouble and "doubleClick" or "click")
    elseif pressed then
        Pointer.fire(pressed, "releaseOutside")
    end
end

-- `amount` is 1 for a notch up and -1 for one down.
function Input.wheel(stage, amount)
    applyMove()
    local node = Pointer.target(stage)
    if node.kind == "text" and node.isMultiline then
        node:setScroll(node.scrollLine - amount)
    end
    Pointer.fire(node, "mouseWheel", amount * WHEEL_DELTA)
end

-- `type` is "keyDown" or "keyUp", and `key` is its name.
function Input.key(stage, type, key)
    tellKey(Focus.current or stage, type, key)
    if type ~= "keyDown" then
        return
    end

    -- after the event: the script can have moved the focus
    local node = Focus.current
    if not TextEditing.isField(node) then
        return
    end
    if key == "tab" then
        focusNextField(stage, node)
    else
        TextEditing.pressKey(node, key)
    end
end

-- Text that was typed: the window gives it apart from the keys, with the accents already in place.
function Input.text(text)
    local node = Focus.current
    if not TextEditing.isInput(node) then
        return
    end
    if node.script then
        -- a script can refuse what is typed
        local event = Events.new("TextEvent", "textInput", true, true)
        event.text = text
        if not Events.dispatch(node.script, event) then
            return
        end
    end
    TextEditing.insert(node, text)
end

function tellKey(node, type, key)
    local code = KeyCodes.of(key)
    if not code then
        return
    end
    local character = KeyCodes.characterOf(key, Modifiers.isShift())
    Events.fireAtNode(node, "KeyboardEvent", type,
        Modifiers.addTo({ keyCode = code, charCode = character }))
end

-- As in the player, what is in the field is then selected.
function focusNextField(stage, node)
    local target = Focus.fieldAfter(stage, node, Modifiers.isShift() and -1 or 1)
    if target then
        Focus.set(target)
        TextEditing.selectAll(target)
    end
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What the mouse and the keys do to a text field: the caret, the selection, typing and erasing.
--
-- The places in a text are between characters, from 1 (before the first) to #codes + 1. The
-- selection goes from `selectionFrom`, where it began, to `selectionTo`, where the caret is, so it
-- can go backwards.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/text/TextField.html
TextEditing = {}

local BLINK_PERIOD = 1 -- seconds, half of them with the caret and half without

-- characters
local BREAK = 13 -- what ends a line in a field
local LINE_FEED = 10 -- in a text that comes from outside; it goes in as a BREAK
local CIRCUMFLEX, BACKSLASH, HYPHEN = 94, 92, 45 -- "^", "\" and "-" in `restrict`

local clock = 0 -- seconds since the caret was last moved

local wakeCaret, selectionOf, replace, erase, copySelection, placeOfKey
local isAllowed, rangeAt

-- Whether the text of a node can be selected or edited. `node` can be nil.
function TextEditing.isField(node)
    return node ~= nil and node.kind == "text" and (node.isInput or node.isSelectable)
end

-- Whether the user can write in a node. `node` can be nil.
function TextEditing.isInput(node)
    return node ~= nil and node.kind == "text" and node.isInput
end

-- The focus came to a field.
function TextEditing.enter(node)
    node.isFocused = true
    wakeCaret(node)
    node:repaint()
end

function TextEditing.leave(node)
    node.isFocused, node.isCaretShown = false, false
    node:repaint()
end

-- The caret of an input field blinks.
function TextEditing.blink(node, dt)
    clock = clock + dt
    local isShown = clock % BLINK_PERIOD < BLINK_PERIOD / 2
    if node.isCaretShown ~= isShown then
        node.isCaretShown = isShown
        node:repaint()
    end
end

-- The button went down on a field, at a point of the stage: the caret goes there. With
-- `isExtending` (the shift key) the selection keeps its other end.
function TextEditing.pressAt(node, x, y, isExtending)
    local place = node:indexAt(node:globalToLocal(x, y))
    if not isExtending then
        node.selectionFrom = place
    end
    node.selectionTo = place
    wakeCaret(node)
    node:repaint()
end

-- The pointer moved to a point of the stage with the button held.
function TextEditing.dragTo(node, x, y)
    node.selectionTo = node:indexAt(node:globalToLocal(x, y))
    node:showCaret()
end

function TextEditing.selectAll(node)
    node:select(1, #node.codes + 1)
end

-- Puts typed or pasted text in place of the selection, as far as the field takes it.
function TextEditing.insert(node, text)
    local first, last = selectionOf(node)
    local room = math.huge
    if node.maxChars > 0 then
        room = node.maxChars - (#node.codes - (last - first))
    end

    local codes = {}
    for _, code in ipairs(HtmlText.codesOf(text)) do
        local isBreak = code == LINE_FEED or code == BREAK
        local isTaken = not isBreak or node.isMultiline
        if #codes < room and isTaken and isAllowed(node.restrict, code) then
            codes[#codes + 1] = isBreak and BREAK or code
        end
    end
    if #codes > 0 then
        replace(node, first, last, codes)
    end
end

-- What the keys that are not typed do to a field: moving, selecting, erasing, the clipboard. `key`
-- is as LÖVE names it.
function TextEditing.pressKey(node, key)
    local isControl = love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui")
    if isControl and key == "a" then
        TextEditing.selectAll(node)
        return
    elseif isControl and (key == "c" or key == "x") then
        copySelection(node, key == "x")
        return
    elseif isControl and key == "v" and node.isInput then
        TextEditing.insert(node, love.system.getClipboardText())
        return
    elseif (key == "backspace" or key == "delete") and node.isInput then
        erase(node, key == "backspace")
        return
    elseif (key == "return" or key == "kpenter") and node.isInput and node.isMultiline then
        TextEditing.insert(node, "\r")
        return
    end

    local isShift = Modifiers.isShift()
    local place = placeOfKey(node, key, isShift)
    if not place then
        return
    end
    node.selectionTo = place
    if not isShift then
        node.selectionFrom = place
    end
    wakeCaret(node)
    node:showCaret()
end

-- The caret is seen as soon as it moves, wherever it was in its blinking. A field that is only read
-- has none.
function wakeCaret(node)
    clock = 0
    node.isCaretShown = node.isInput == true
end

-- Both ends, in the order of the text.
function selectionOf(node)
    return math.min(node.selectionFrom, node.selectionTo),
        math.max(node.selectionFrom, node.selectionTo)
end

-- Writes `codes` in the place of what is from `first` to before `last`, and leaves the caret after
-- them. Only for input fields.
function replace(node, first, last, codes)
    node:replace(first, last, codes)
    local place = first + #codes
    node.selectionFrom, node.selectionTo = place, place
    wakeCaret(node)
    node:showCaret()
    if node.script then
        Events.fire(node.script, "Event", "change", true)
    end
end

-- Takes out the selection or, without one, the character before or after the caret.
function erase(node, isBefore)
    local first, last = selectionOf(node)
    if first == last then
        if isBefore then
            first = math.max(1, first - 1)
        else
            last = math.min(#node.codes + 1, last + 1)
        end
    end
    replace(node, first, last, {})
end

-- To the clipboard; a password does not go there.
function copySelection(node, isCut)
    local first, last = selectionOf(node)
    if first == last or node.isPassword then
        return
    end
    love.system.setClipboardText(node:text(first, last - 1))
    if isCut and node.isInput then
        replace(node, first, last, {})
    end
end

-- Where a key takes the caret, nil for one that does not move it. The arrows up and down go to the
-- ends of the text.
function placeOfKey(node, key, isShift)
    local first, last = selectionOf(node)
    local isLeaving = first < last and not isShift -- the arrows leave a selection by its ends
    if key == "left" then
        return isLeaving and first or math.max(1, node.selectionTo - 1)
    elseif key == "right" then
        return isLeaving and last or math.min(#node.codes + 1, node.selectionTo + 1)
    elseif key == "home" or key == "up" then
        return 1
    elseif key == "end" or key == "down" then
        return #node.codes + 1
    end
    return nil
end

-- Whether TextField.restrict lets a character be typed. It has characters and ranges, and those
-- after a "^" are left out: "A-Z 0-9", "^a-z", "a-z^aeiou". A "\" comes before a "^", "-" or "\"
-- that is meant as itself.
function isAllowed(restrict, code)
    if not restrict then
        return true
    end
    local codes = HtmlText.codesOf(restrict)
    -- one that starts by leaving out takes all the rest
    local isIncluding, isTaken = true, codes[1] == CIRCUMFLEX
    local place = 1
    while place <= #codes do
        local first, last, following = rangeAt(codes, place)
        if codes[place] == CIRCUMFLEX then
            isIncluding = not isIncluding
        elseif code >= first and code <= last then
            -- the last one that speaks of a character decides
            isTaken = isIncluding
        end
        place = following
    end
    return isTaken
end

-- What `restrict` has at a place: the first and the last character of a range, the same one twice
-- when it is alone, and the place of what comes after. A "^" without a "\" is always alone.
function rangeAt(codes, place)
    local first = codes[place]
    if first == CIRCUMFLEX then
        return first, first, place + 1
    end
    if first == BACKSLASH and codes[place + 1] then
        place = place + 1
        first = codes[place]
    end
    if codes[place + 1] == HYPHEN and codes[place + 2] then
        return first, codes[place + 2], place + 3
    end
    return first, first, place + 1
end

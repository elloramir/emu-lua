-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.InteractiveObject: what takes the mouse and the keyboard. The marks of the mouse
-- are fields of the node, where player/input/ looks for them.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/InteractiveObject.html
local rawget, rawset = rawget, rawset

local NULL = AVMValues.NULL

local methods, getters, setters = {}, {}, {}

function getters.mouseEnabled(this)
    return rawget(this, "__node").mouseEnabled ~= false
end

function setters.mouseEnabled(this, value)
    rawget(this, "__node").mouseEnabled = AVMValues.truthy(value)
end

function getters.doubleClickEnabled(this)
    return rawget(this, "__node").doubleClickEnabled or false
end

function setters.doubleClickEnabled(this, value)
    rawget(this, "__node").doubleClickEnabled = AVMValues.truthy(value)
end

-- Until a script writes it, on for what is there to be used: buttons, and fields to write in.
-- It is kept in the object, in `__tabEnabled`, and the tab key does not know of it: Focus looks at
-- the `tabEnabled` of the node, which nobody writes.
function getters.tabEnabled(this)
    local isSet = rawget(this, "__tabEnabled")
    if isSet ~= nil then
        return isSet
    end
    local node = rawget(this, "__node")
    return node.kind == "button" or node.isInput == true or node.buttonMode == true
end

function setters.tabEnabled(this, value)
    rawset(this, "__tabEnabled", AVMValues.truthy(value))
end

function methods.requestSoftKeyboard()
    return false
end

Bridge.InteractiveObject = {
    slots = {
        tabIndex = { "int", -1 },
        focusRect = { nil, NULL },
        contextMenu = { "object", NULL },
        needsSoftKeyboard = { "Boolean", false },
        softKeyboardInputAreaOfInterest = { "object", NULL },
    },
    methods = methods,
    getters = getters,
    setters = setters,
}

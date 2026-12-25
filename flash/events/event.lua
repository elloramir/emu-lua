-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.events.Event. The classes that extend it are in flash/events/types.lua.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/events/Event.html
--
-- What a listener did is in `__stopped` ("later": the listeners of this object still run; "now":
-- not even those) and in `__prevented`.
local rawget, rawset = rawget, rawset
local NULL = AVMValues.NULL
local HIDDEN_PREFIX = AVMValues.HIDDEN_PREFIX

local methods = {}

local constants = {
    ACTIVATE = "activate", ADDED = "added", ADDED_TO_STAGE = "addedToStage",
    BROWSER_ZOOM_CHANGE = "browserZoomChange", CANCEL = "cancel", CHANGE = "change",
    CLEAR = "clear", CLOSE = "close", CLOSING = "closing", COMPLETE = "complete",
    CONNECT = "connect", CONTEXT3D_CREATE = "context3DCreate", COPY = "copy", CUT = "cut",
    DEACTIVATE = "deactivate", DISPLAYING = "displaying", ENTER_FRAME = "enterFrame",
    EXITING = "exiting", EXIT_FRAME = "exitFrame", FRAME_CONSTRUCTED = "frameConstructed",
    FRAME_LABEL = "frameLabel", FULLSCREEN = "fullScreen", ID3 = "id3", INIT = "init",
    MOUSE_LEAVE = "mouseLeave", OPEN = "open", PASTE = "paste", REMOVED = "removed",
    REMOVED_FROM_STAGE = "removedFromStage", RENDER = "render", RESIZE = "resize",
    SCROLL = "scroll", SELECT = "select", SELECT_ALL = "selectAll",
    SOUND_COMPLETE = "soundComplete", TAB_CHILDREN_CHANGE = "tabChildrenChange",
    TAB_ENABLED_CHANGE = "tabEnabledChange", TAB_INDEX_CHANGE = "tabIndexChange",
    UNLOAD = "unload", USER_IDLE = "userIdle", USER_PRESENT = "userPresent",
}

local init

-- What the player keeps in the event (the names with `__`) stays behind: the copy was not
-- stopped by anybody.
function methods.clone(this)
    local copy = AVMClass.allocate(getmetatable(this))
    for name, value in pairs(this) do
        if type(name) ~= "string" or name:sub(1, #HIDDEN_PREFIX) ~= HIDDEN_PREFIX then
            rawset(copy, name, value)
        end
    end
    copy.target, copy.currentTarget = NULL, NULL
    return copy
end

function methods.stopPropagation(this)
    rawset(this, "__stopped", rawget(this, "__stopped") or "later")
end

function methods.stopImmediatePropagation(this)
    rawset(this, "__stopped", "now")
end

function methods.preventDefault(this)
    if this.cancelable then
        rawset(this, "__prevented", true)
    end
end

function methods.isDefaultPrevented(this)
    return rawget(this, "__prevented") == true
end

function methods.toString(this)
    return ('[%s type="%s" bubbles=%s cancelable=%s eventPhase=%d]'):format(
        getmetatable(this).name, this.type, tostring(this.bubbles),
        tostring(this.cancelable), this.eventPhase)
end

-- For the toString of the events of a script: "[LevelEvent level=3 name=forest]".
function methods.formatToString(this, name, ...)
    local parts = { "[" .. name }
    for i = 1, select("#", ...) do
        local field = select(i, ...)
        parts[#parts + 1] = field .. "=" .. AVMValues.text(this[field])
    end
    return table.concat(parts, " ") .. "]"
end

function init(this, type, bubbles, cancelable)
    this.type = type
    this.bubbles = bubbles or false
    this.cancelable = cancelable or false
end

Bridge.Event = {
    slots = {
        type = { "String", NULL }, bubbles = { "Boolean", false },
        cancelable = { "Boolean", false }, eventPhase = { "uint", 2 },
        target = { "object", NULL }, currentTarget = { "object", NULL },
    },
    init = init,
    methods = methods,
    statics = constants,
}

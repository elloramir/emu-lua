-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The classes that extend Event, class -> { parameters, constants, bubbles, methods }:
--   parameters  what its constructor takes after the three of Event, in order, with those of the
--               class above first; each is a field of the event: { name, type, default }, the type
--               as in AVMClass.define
--   constants   the names of its types: { CLICK = "click" }
--   bubbles     whether it does when the script does not say; false without it
--   methods     only if it has any
-- What each one extends is in flash/bridge.lua.
--
-- The parameters are in the order of the constructors in the reference, as far as they go, but for
-- four:
--   MouseEvent          stageX and stageY are where Flash has commandKey and controlKey
--   TouchEvent          stageX and stageY are where Flash has sizeX and sizeY
--   AsyncErrorEvent     Flash has no errorID between the text and the error
--   UncaughtErrorEvent  Flash takes only the error, with no text or errorID before it
-- A script that gives those by hand finds them in the wrong field.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/events/package-detail.html
local NULL = AVMValues.NULL

local initEvent = Bridge.Event.init

-- the parameters that a class shares with the ones that extend it
local TEXT = { "text", "String", "" }
local ERROR_ID = { "errorID", "int", 0 }
local ERROR = { "error", "object", NULL }

local updateAfterEvent, bridgeOf

-- The picture is drawn every frame, so there is nothing to ask for.
function updateAfterEvent()
end

local TYPES = {
    -- mouse, touch and keyboard

    MouseEvent = {
        bubbles = true,
        parameters = {
            { "localX", "Number", 0 }, { "localY", "Number", 0 },
            { "relatedObject", "object", NULL }, { "ctrlKey", "Boolean", false },
            { "altKey", "Boolean", false }, { "shiftKey", "Boolean", false },
            { "buttonDown", "Boolean", false }, { "delta", "int", 0 },
            { "stageX", "Number", 0 }, { "stageY", "Number", 0 },
        },
        constants = {
            CLICK = "click", CONTEXT_MENU = "contextMenu", DOUBLE_CLICK = "doubleClick",
            MIDDLE_CLICK = "middleClick", MIDDLE_MOUSE_DOWN = "middleMouseDown",
            MIDDLE_MOUSE_UP = "middleMouseUp", MOUSE_DOWN = "mouseDown", MOUSE_MOVE = "mouseMove",
            MOUSE_OUT = "mouseOut", MOUSE_OVER = "mouseOver", MOUSE_UP = "mouseUp",
            MOUSE_WHEEL = "mouseWheel", RELEASE_OUTSIDE = "releaseOutside",
            RIGHT_CLICK = "rightClick", RIGHT_MOUSE_DOWN = "rightMouseDown",
            RIGHT_MOUSE_UP = "rightMouseUp", ROLL_OUT = "rollOut", ROLL_OVER = "rollOver",
        },
        methods = { updateAfterEvent = updateAfterEvent },
    },

    TouchEvent = {
        bubbles = true,
        parameters = {
            { "touchPointID", "int", 0 }, { "isPrimaryTouchPoint", "Boolean", false },
            { "localX", "Number", 0 }, { "localY", "Number", 0 },
            { "stageX", "Number", 0 }, { "stageY", "Number", 0 },
        },
        constants = {
            TOUCH_BEGIN = "touchBegin", TOUCH_END = "touchEnd", TOUCH_MOVE = "touchMove",
            TOUCH_OVER = "touchOver", TOUCH_OUT = "touchOut", TOUCH_TAP = "touchTap",
            TOUCH_ROLL_OVER = "touchRollOver", TOUCH_ROLL_OUT = "touchRollOut",
        },
    },

    KeyboardEvent = {
        bubbles = true,
        parameters = {
            { "charCode", "uint", 0 }, { "keyCode", "uint", 0 }, { "keyLocation", "uint", 0 },
            { "ctrlKey", "Boolean", false }, { "altKey", "Boolean", false },
            { "shiftKey", "Boolean", false },
        },
        constants = { KEY_DOWN = "keyDown", KEY_UP = "keyUp" },
        methods = { updateAfterEvent = updateAfterEvent },
    },

    FocusEvent = {
        bubbles = true,
        parameters = {
            { "relatedObject", "object", NULL }, { "shiftKey", "Boolean", false },
            { "keyCode", "uint", 0 },
        },
        constants = {
            FOCUS_IN = "focusIn", FOCUS_OUT = "focusOut", KEY_FOCUS_CHANGE = "keyFocusChange",
            MOUSE_FOCUS_CHANGE = "mouseFocusChange",
        },
    },

    GameInputEvent = {
        parameters = { { "device", "object", NULL } },
        constants = { DEVICE_ADDED = "deviceAdded", DEVICE_REMOVED = "deviceRemoved" },
    },

    ContextMenuEvent = {
        parameters = { { "mouseTarget", "object", NULL }, { "contextMenuOwner", "object", NULL } },
        constants = { MENU_ITEM_SELECT = "menuItemSelect", MENU_SELECT = "menuSelect" },
    },

    -- text

    TextEvent = {
        parameters = { TEXT },
        constants = { LINK = "link", TEXT_INPUT = "textInput" },
    },

    IMEEvent = {
        parameters = { TEXT },
        constants = { IME_COMPOSITION = "imeComposition" },
    },

    -- errors: they are TextEvents because the text is the message

    ErrorEvent = {
        parameters = { TEXT, ERROR_ID },
        constants = { ERROR = "error" },
    },

    IOErrorEvent = {
        parameters = { TEXT, ERROR_ID },
        constants = {
            IO_ERROR = "ioError", NETWORK_ERROR = "networkError", DISK_ERROR = "diskError",
            VERIFY_ERROR = "verifyError",
        },
    },

    SecurityErrorEvent = {
        parameters = { TEXT, ERROR_ID },
        constants = { SECURITY_ERROR = "securityError" },
    },

    AsyncErrorEvent = {
        parameters = { TEXT, ERROR_ID, ERROR },
        constants = { ASYNC_ERROR = "asyncError" },
    },

    UncaughtErrorEvent = {
        parameters = { TEXT, ERROR_ID, ERROR },
        constants = { UNCAUGHT_ERROR = "uncaughtError" },
    },

    -- network

    ProgressEvent = {
        parameters = { { "bytesLoaded", "Number", 0 }, { "bytesTotal", "Number", 0 } },
        constants = { PROGRESS = "progress", SOCKET_DATA = "socketData" },
    },

    HTTPStatusEvent = {
        parameters = { { "status", "int", 0 } },
        constants = { HTTP_STATUS = "httpStatus", HTTP_RESPONSE_STATUS = "httpResponseStatus" },
    },

    DataEvent = {
        parameters = { TEXT },
        constants = { DATA = "data", UPLOAD_COMPLETE_DATA = "uploadCompleteData" },
    },

    NetStatusEvent = {
        parameters = { { "info", "object", NULL } },
        constants = { NET_STATUS = "netStatus" },
    },

    SyncEvent = {
        parameters = { { "changeList", "object", NULL } },
        constants = { SYNC = "sync" },
    },

    -- the rest

    TimerEvent = {
        constants = { TIMER = "timer", TIMER_COMPLETE = "timerComplete" },
    },

    StatusEvent = {
        parameters = { { "code", "String", "" }, { "level", "String", "" } },
        constants = { STATUS = "status" },
    },

    FullScreenEvent = {
        parameters = { { "fullScreen", "Boolean", false } },
        constants = { FULL_SCREEN = "fullScreen" },
    },
}

-- Each class gets its own constructor, which keeps its list of parameters: the class of the event
-- may be one of a script, that extends it.
function bridgeOf(type)
    local parameters = type.parameters or {}
    local slots = {}
    for _, parameter in ipairs(parameters) do
        slots[parameter[1]] = { parameter[2], parameter[3] }
    end

    local function init(this, name, isBubbling, isCancelable, ...)
        if isBubbling == nil then
            isBubbling = type.bubbles
        end
        initEvent(this, name, isBubbling, isCancelable)
        for i, parameter in ipairs(parameters) do
            local value = select(i, ...)
            if value ~= nil then
                this[parameter[1]] = value
            end
        end
    end
    return { slots = slots, init = init, methods = type.methods, statics = type.constants }
end

for name, type in pairs(TYPES) do
    Bridge[name] = bridgeOf(type)
end

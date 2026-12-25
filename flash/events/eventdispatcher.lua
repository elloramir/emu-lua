-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.events.EventDispatcher, the class above every object that can be listened to. The work is
-- in player/events.lua.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/events/EventDispatcher.html
local rawset = rawset
local NULL = AVMValues.NULL

local methods = {
    addEventListener = Events.addListener,
    removeEventListener = Events.removeListener,
    hasEventListener = Events.hasListener,
    willTrigger = Events.isHeard,
}

local init

-- An event that was already dispatched has a target: what goes out again is a copy.
function methods.dispatchEvent(this, event)
    if event.target ~= NULL and event.target ~= nil then
        event = event:clone()
    end
    return Events.dispatch(this, event)
end

-- `target` is who the events are said to come from, for a class that has a dispatcher instead of
-- extending it.
function init(this, target)
    if target and target ~= NULL then
        rawset(this, "__target", target)
    end
end

Bridge.EventDispatcher = { init = init, methods = methods }

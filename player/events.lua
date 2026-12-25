-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Who listens to what, and how an event gets there. The scripts see it as the class
-- EventDispatcher (flash/events/eventdispatcher.lua). The player uses:
--   Events.fire         makes an event and dispatches it to an object
--   Events.fireIoError  the same, for a load or a connection that failed
--   Events.fireAtNode   the same, for what happened to a node of the display list
--   Events.broadcast    gives one event to every object that listens to it, on the stage or not
--
-- The listeners of an object are in its `__listeners`: type -> list of { fn, isCapture, priority },
-- the first to run first. A list is never changed, but replaced: one that is being run stays whole.
--
-- The order (down to the target, the target, back up) is the one of the DOM:
-- https://dom.spec.whatwg.org/#dispatching-events
Events = {}

local NULL = AVMValues.NULL
local rawget, rawset = rawget, rawset

-- Event.eventPhase
local CAPTURING, AT_TARGET, BUBBLING = 1, 2, 3

-- type -> the objects that listen to it, for the events that go to all of them and not to a target.
-- A list has holes where one stopped listening, and `count`, the last place used.
local broadcastLists = {
    enterFrame = {}, exitFrame = {}, frameConstructed = {}, render = {},
    activate = {}, deactivate = {},
}
for _, list in pairs(broadcastLists) do
    setmetatable(list, { __mode = "v" }) -- to listen does not keep an object alive
    list.count = 0
end

local package = AVMNatives.package("flash.events")

local pathOf, runListeners, closeGaps
local listenersOf, setListeners, withListener, noteFirstListener, forgetListener

-- Dispatches an event of the class `className` made here. `fields` are what it has besides a type.
function Events.fire(object, className, type, bubbles, fields)
    local event = Events.new(className, type, bubbles, false)
    if fields then
        for name, value in pairs(fields) do
            event[name] = value
        end
    end
    Events.dispatch(object, event)
end

-- Dispatches an IOErrorEvent. `message` is the whole text, as in "Error #2032: Stream Error.", and
-- `errorID` the number.
function Events.fireIoError(object, message, errorID)
    Events.fire(object, "IOErrorEvent", "ioError", false, { text = message, errorID = errorID })
end

-- Dispatches an event that bubbles, about a node. A shape has no object of its own to listen: the
-- target is then the first node above it that has one.
function Events.fireAtNode(node, className, type, fields)
    while node.parent and not node.script do
        node = node.parent
    end
    if node.script then
        Events.fire(node.script, className, type, true, fields)
    end
end

-- An event that no constructor ran for: a script never sees it being made.
function Events.new(className, type, bubbles, isCancelable)
    local event = AVMClass.allocate(AVMClass.traitsOf(package[className]))
    event.type = type
    event.bubbles = bubbles or false
    event.cancelable = isCancelable or false
    return event
end

-- Runs the listeners of `object` and, for a node, of what is above it. Answers false when one of
-- them asked for the default not to happen.
function Events.dispatch(object, event)
    local type = event.type

    -- an EventDispatcher can speak for another object, see its constructor
    object = rawget(object, "__target") or object
    event.target = object
    event.__stopped = nil

    -- from the top down to the target
    local path = pathOf(object, type)
    if path then
        event.eventPhase = CAPTURING
        for i = #path, 1, -1 do
            if event.__stopped then
                return not event.__prevented
            end
            runListeners(path[i], event, true)
        end
    end

    if not event.__stopped then
        event.eventPhase = AT_TARGET
        runListeners(object, event, false)
    end

    -- and back up
    if path and event.bubbles then
        event.eventPhase = BUBBLING
        for i = 1, #path do
            if event.__stopped then
                break
            end
            runListeners(path[i], event, false)
        end
    end
    return not event.__prevented
end

-- `type` is one of `broadcastLists`. All get the same event object.
function Events.broadcast(type)
    local list = broadcastLists[type]
    -- who starts to listen while it runs waits for the next one
    local count = list.count
    if count == 0 then
        return
    end

    local event = Events.new("Event", type)
    event.eventPhase = AT_TARGET
    for i = 1, count do
        local object = list[i]
        if object and listenersOf(object, type) then
            event.target = object
            event.__stopped = nil
            runListeners(object, event, false)
        end
    end
    closeGaps(list, type)
end

-- Whether `object` itself has a listener for `type`.
function Events.hasListener(object, type)
    return listenersOf(object, type) ~= nil
end

-- Whether `object`, or anything above it, has a listener for `type`.
function Events.isHeard(object, type)
    local node = Script.node(object)
    if not node then
        return listenersOf(object, type) ~= nil
    end
    while node do
        if node.script and listenersOf(node.script, type) then
            return true
        end
        node = node.parent
    end
    return false
end

-- `fn` is a function object of ActionScript. The same one is added only once to each phase. The
-- useWeakReference that scripts give after the priority is ignored: a listener is always kept.
function Events.addListener(object, type, fn, isCapture, priority)
    if fn == nil or fn == NULL then
        AVMRuntime.throw("TypeError", 2007, "Parameter listener must be non-null.")
    end
    isCapture = isCapture == true

    local list = listenersOf(object, type) or {}
    for _, listener in ipairs(list) do
        if listener.fn == fn and listener.isCapture == isCapture then
            return
        end
    end
    local listener = { fn = fn, isCapture = isCapture, priority = priority or 0 }
    setListeners(object, type, withListener(list, listener))

    if #list == 0 then
        noteFirstListener(object, type)
    end
end

function Events.removeListener(object, type, fn, isCapture)
    local list = listenersOf(object, type)
    if not list then
        return
    end
    isCapture = isCapture == true

    local kept = {}
    for _, listener in ipairs(list) do
        if listener.fn ~= fn or listener.isCapture ~= isCapture then
            kept[#kept + 1] = listener
        end
    end
    setListeners(object, type, kept)

    if #kept == 0 then
        forgetListener(object, type)
    end
end

-- The objects above `object` that listen to `type`, from the closest. Nil for none.
function pathOf(object, type)
    local node = Script.node(object)
    if not node then
        return nil
    end
    local path = nil
    node = node.parent
    while node do
        if node.script and listenersOf(node.script, type) then
            path = path or {}
            path[#path + 1] = node.script
        end
        node = node.parent
    end
    return path
end

-- An error in a listener is reported and does not keep the others from running.
function runListeners(object, event, isCapture)
    local list = listenersOf(object, event.type)
    if not list then
        return
    end
    event.currentTarget = object
    for i = 1, #list do
        local listener = list[i]
        if listener.isCapture == isCapture then
            local fn = listener.fn
            AVMRuntime.run(fn.__fn, fn.__this or object, event)
            if event.__stopped == "now" then
                return
            end
        end
    end
end

-- Takes out of one of `broadcastLists` the places of who went away or no longer listens.
function closeGaps(list, type)
    local kept, total = 0, list.count
    for i = 1, total do
        local object = list[i]
        list[i] = nil
        if object and listenersOf(object, type) then
            kept = kept + 1
            list[kept] = object
        end
    end
    list.count = kept
end

function listenersOf(object, type)
    local all = rawget(object, "__listeners")
    return all and all[type]
end

-- `list` can be empty.
function setListeners(object, type, list)
    local all = rawget(object, "__listeners")
    if not all then
        all = {}
        rawset(object, "__listeners", all)
    end
    all[type] = #list > 0 and list or nil
end

-- A copy of `list` with one more: before the first of a lower priority, after its equals.
function withListener(list, listener)
    local joined, isPlaced = {}, false
    for _, other in ipairs(list) do
        if not isPlaced and listener.priority > other.priority then
            joined[#joined + 1] = listener
            isPlaced = true
        end
        joined[#joined + 1] = other
    end
    if not isPlaced then
        joined[#joined + 1] = listener
    end
    return joined
end

-- Who gives the event has to find the object: Events.broadcast looks at its lists, and
-- player/script.lua at the mark `wantsStage` of the nodes.
function noteFirstListener(object, type)
    local list = broadcastLists[type]
    if list then
        list.count = list.count + 1
        list[list.count] = object
        return
    end
    if type ~= "addedToStage" and type ~= "removedFromStage" then
        return
    end
    local node = Script.node(object)
    if node then
        node:markUp("wantsStage")
    end
end

-- Only leaves a hole: a broadcast can be going through the list now.
function forgetListener(object, type)
    local list = broadcastLists[type]
    if not list then
        return
    end
    for i = 1, list.count do
        if list[i] == object then
            list[i] = nil
        end
    end
end

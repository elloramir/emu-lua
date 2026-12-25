-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.utils.Timer, over player/clock.lua. A timer keeps its fields in `__delay` (in
-- milliseconds), `__repeat` (0 for without end) and `__count`, and while it runs its number in the
-- Clock in `__clock`.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/utils/Timer.html
local rawget, rawset = rawget, rawset

local methods, getters, setters = {}, {}, {}

local init, onTime

function methods.start(this)
    if not rawget(this, "__clock") then
        rawset(this, "__clock", Clock.after(rawget(this, "__delay"), true, onTime, this))
    end
end

function methods.stop(this)
    local number = rawget(this, "__clock")
    if number then
        Clock.cancel(number)
        rawset(this, "__clock", nil)
    end
end

function methods.reset(this)
    methods.stop(this)
    rawset(this, "__count", 0)
end

function getters.delay(this)
    return rawget(this, "__delay")
end

-- One that is running starts to count again.
function setters.delay(this, value)
    rawset(this, "__delay", value)
    if rawget(this, "__clock") then
        methods.stop(this)
        methods.start(this)
    end
end

function getters.repeatCount(this)
    return rawget(this, "__repeat")
end

function setters.repeatCount(this, value)
    rawset(this, "__repeat", value)
    if value ~= 0 and rawget(this, "__count") >= value then
        methods.stop(this)
    end
end

function getters.currentCount(this)
    return rawget(this, "__count")
end

function getters.running(this)
    return rawget(this, "__clock") ~= nil
end

function onTime(timer)
    local count, limit = rawget(timer, "__count") + 1, rawget(timer, "__repeat")
    rawset(timer, "__count", count)

    -- it is stopped before anybody hears of it: a listener can start it again
    local isLast = limit > 0 and count >= limit
    if isLast then
        methods.stop(timer)
    end
    Events.fire(timer, "TimerEvent", "timer")
    if isLast then
        Events.fire(timer, "TimerEvent", "timerComplete")
    end
end

function init(this, delay, repeatCount)
    rawset(this, "__delay", delay)
    rawset(this, "__repeat", repeatCount or 0)
    rawset(this, "__count", 0)
end

Bridge.Timer = {
    init = init,
    methods = methods,
    getters = getters,
    setters = setters,
}

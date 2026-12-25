-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Throwing, catching and reporting. Part of AVMRuntime (avm/runtime.lua).
--
-- A script can throw any value, so what goes through error() is a table with the value in it, and
-- AVMRuntime.THROWN as its metatable. The errors of Lua itself, like indexing undefined (nil),
-- become the ones of the player that a script expects. Null throws by itself (avm/values.lua).
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/runtimeErrors.html
local rawget, rawset, type, getmetatable = rawget, rawset, type, getmetatable
local error = error

local NULL = AVMValues.NULL

-- The metatable of what a script throws, { value, trace }: it tells it from the errors of Lua.
AVMRuntime.THROWN = {}

-- Lua message of a common error -> what the player throws for it: { pattern, class, id, message }.
local LUA_ERRORS = {
    { "attempt to index", "TypeError", 1009,
        "Cannot access a property or method of a null object reference." },
    { "attempt to call", "TypeError", 1006, "value is not a function." },
    { "stack overflow", "Error", 1023, "Stack overflow occurred." },
    { "attempt to perform arithmetic", "TypeError", 1034, "Type Coercion failed." },
    { "attempt to compare", "TypeError", 1034, "Type Coercion failed." },
    { "attempt to concatenate", "TypeError", 1034, "Type Coercion failed." },
}

local errorOf

-- `throw value`. An object keeps the trace of the first place it was thrown from.
function AVMRuntime.throwValue(value)
    if type(value) == "table" and value ~= NULL and rawget(value, "__trace") == nil then
        rawset(value, "__trace", debug.traceback("", 2))
    end
    error(setmetatable({ value = value }, AVMRuntime.THROWN), 0)
end

-- Throws one of the errors of the player, by the name of its class.
function AVMRuntime.throw(className, id, message)
    local packages = AVMNatives.packages
    local class = packages[""][className] or packages["flash.errors"][className]
    local err = AVMClass.construct(class, "Error #" .. id .. ": " .. message, id)
    AVMRuntime.throwValue(err)
end

function AVMRuntime.throwNull(name)
    AVMRuntime.throw("TypeError", 1009, "Cannot access a property or method of a null object "
        .. "reference. (" .. tostring(name) .. ")")
end

-- What a script gets in a catch for what pcall gave: what was thrown, or an Error for the ones of
-- Lua.
function AVMRuntime.caught(problem)
    if getmetatable(problem) == AVMRuntime.THROWN then
        return problem.value
    end
    local message = tostring(problem)
    for _, known in ipairs(LUA_ERRORS) do
        if message:find(known[1], 1, true) then
            local className, id = known[2], known[3]
            return errorOf(className, "Error #" .. id .. ": " .. known[4], id, message)
        end
    end
    return errorOf("Error", message, 0, message)
end

-- Where a method goes on after `problem` in the try block of instruction `pc`: the handler and the
-- value caught. Raises it again when no handler takes it.
function AVMRuntime.handlerOf(unit, pc, problem)
    local value = nil
    for _, handler in ipairs(unit.decoded.handlers) do
        if pc and pc >= handler.from and pc < handler.to then
            if value == nil then
                value = AVMRuntime.caught(problem)
            end

            -- a catch with no type takes anything
            if AVMClass.isAnyType(handler.type) then
                return handler.target, value
            end
            local class = unit.domain:value(handler.type)
            if class and AVMRuntime.isType(value, class) then
                return handler.target, value
            end
        end
    end
    error(problem, 0)
end

-- Runs a function(this, ...) from outside any script. An error is reported and ends only this call.
-- Answers whether it finished, and its result.
function AVMRuntime.run(fn, this, ...)
    local ok, result = xpcall(fn, AVMRuntime.traced, this, ...)
    if not ok then
        Report.failure(result)
        return false, result
    end
    return true, result
end

-- The handler of xpcall: notes where the error was.
function AVMRuntime.traced(problem)
    if getmetatable(problem) == AVMRuntime.THROWN then
        local value = problem.value
        problem.trace = type(value) == "table" and value ~= NULL and rawget(value, "__trace")
            or debug.traceback("", 2)
        return problem
    end
    return setmetatable({
        value = AVMRuntime.caught(problem),
        trace = tostring(problem) .. "\n" .. debug.traceback("", 2),
    }, AVMRuntime.THROWN)
end

-- An Error object of the class `className`, for an error of Lua whose message is `trace`.
function errorOf(className, message, id, trace)
    local value = AVMClass.construct(AVMNatives.packages[""][className], message, id)
    rawset(value, "__trace", trace)
    return value
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Function of ActionScript: { __fn, __this }, made by AVMRuntime.functionOf. `__fn` is the Lua
-- function(this, ...), and `__this` is there when the function was taken from an object.
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Function.html
local rawget, rawset = rawget, rawset
local NULL = AVMValues.NULL

local methods, getters, setters = {}, {}, {}

local callFunction

function getters.length(this)
    return rawget(this, "__length") or 0
end

-- Made when it is first asked for: most functions are never used as a constructor.
function getters.prototype(this)
    local prototype = rawget(this, "__prototype")
    if not prototype then
        prototype = setmetatable({}, AVMRuntime.ObjectTraits)
        rawset(this, "__prototype", prototype)
    end
    return prototype
end

function setters.prototype(this, value)
    rawset(this, "__prototype", value)
end

function methods.call(this, receiver, ...)
    return this(receiver, ...)
end

function methods.apply(this, receiver, args)
    if args == nil or args == NULL then
        return this(receiver)
    end
    return this(receiver, AVMArray.values(args))
end

function methods.toString()
    return "function Function() {}"
end

-- What fn(this, ...) does. A function taken from an object (a bound method) always runs on that
-- object, whatever `this` it is called with:
-- https://help.adobe.com/en_US/as3/learn/WS5b3ccc516d4fbf351e63e3d118a9b90204-7f36.html
function callFunction(fn, this, ...)
    local own = fn.__this
    if own ~= nil then
        return fn.__fn(own, ...)
    end
    return fn.__fn(this, ...)
end

local FunctionClass = AVMNatives.define({
    name = "Function",
    isFunction = true,
    accepts = AVMClass.isClass, -- a class object also passes for a Function
    methods = methods,
    getters = getters,
    setters = setters,
})

AVMRuntime.FunctionTraits = AVMClass.traitsOf(FunctionClass)
AVMRuntime.FunctionTraits.__call = callFunction

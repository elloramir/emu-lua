-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Boolean of ActionScript: true and false of Lua.
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Boolean.html
local methods = {}

local call, accepts

function methods.toString(this)
    return this and "true" or "false"
end

function methods.valueOf(this)
    return this
end

function call(_, value)
    return AVMValues.truthy(value)
end

function accepts(value)
    return type(value) == "boolean"
end

local BooleanClass = AVMNatives.define({
    name = "Boolean",
    make = AVMValues.truthy,
    call = call,
    accepts = accepts,
    methods = methods,
})

-- Lua booleans answer to these methods: the compiled code writes b:toString().
debug.setmetatable(true, AVMClass.traitsOf(BooleanClass))

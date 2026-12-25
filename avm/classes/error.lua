-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Error of ActionScript and the classes that extend it. The ones the machine throws are made by
-- AVMRuntime.throw, by the name of the class.
-- References: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Error.html
-- and, for the numbers,
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/runtimeErrors.html
local rawget, rawset = rawget, rawset
local text, int = AVMValues.text, AVMValues.int

-- Package -> the errors in it, that have nothing of their own but the name.
local DERIVED = {
    [""] = {
        "ArgumentError", "DefinitionError", "EvalError", "RangeError", "ReferenceError",
        "SecurityError", "SyntaxError", "TypeError", "URIError", "VerifyError",
    },
    ["flash.errors"] = {
        "IOError", "EOFError", "IllegalOperationError", "MemoryError", "ScriptTimeoutError",
        "StackOverflowError", "InvalidSWFError",
    },
}

local methods, getters = {}, {}

local init

function getters.errorID(this)
    return rawget(this, "__id") or 0
end

-- `__trace` is where it was thrown, a trace of Lua: AVMRuntime.throwValue notes it.
function methods.getStackTrace(this)
    return text(this) .. "\n" .. (rawget(this, "__trace") or "")
end

function methods.toString(this)
    if this.message == "" then
        return this.name
    end
    return this.name .. ": " .. this.message
end

function init(this, message, id)
    this.message = message == nil and "" or text(message)
    this.name = getmetatable(this).name
    rawset(this, "__id", id and int(id) or 0)
end

local ErrorClass = AVMNatives.define({
    name = "Error",
    init = init,
    call = AVMClass.construct, -- Error("...") without `new` makes one too
    slots = { message = { "String", "" }, name = { "String", "Error" } },
    methods = methods,
    getters = getters,
})

for uri, names in pairs(DERIVED) do
    for _, name in ipairs(names) do
        AVMNatives.define({ name = name, uri = uri, super = ErrorClass })
    end
end

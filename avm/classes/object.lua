-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Object of ActionScript: a Lua table with the properties as fields, and also the class above all
-- the others.
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Object.html
local NULL = AVMValues.NULL

local methods = {}

local make, call, accepts, init

function methods.hasOwnProperty(this, name)
    local traits = getmetatable(this)
    if type(this) == "table" then
        -- the items of an array are kept by number, and `name` can be "3"
        local index = traits.isArray and tonumber(name)
        if rawget(this, index or AVMRuntime.keyOf(name)) ~= nil then
            return true
        end
    end
    if traits.isXML then
        return AVMXML.has(this, name)
    end
    return traits.kinds[AVMRuntime.keyOf(name)] ~= nil
end

-- A loop goes through what the script added to the object, and not through what its class has.
function methods.propertyIsEnumerable(this, name)
    return rawget(this, name) ~= nil and not getmetatable(this).kinds[name]
end

function methods.setPropertyIsEnumerable()
end

function methods.isPrototypeOf(this, value)
    if not AVMValues.isObject(value) then
        return false
    end
    local class = getmetatable(value).class
    return class ~= nil and rawget(class, "__prototype") == this
end

function methods.toString(this)
    return "[object " .. (getmetatable(this).name or "Object") .. "]"
end

function methods.toLocaleString(this)
    return this:toString()
end

function methods.valueOf(this)
    return this
end

function make()
    return setmetatable({}, AVMRuntime.ObjectTraits)
end

function call(_, value)
    if value == nil or value == NULL then
        return make()
    end
    return value
end

function accepts(value)
    return value ~= nil and value ~= NULL
end

function init()
end

AVMNatives.Object = AVMNatives.define({
    name = "Object",
    super = false,
    make = make,
    call = call,
    accepts = accepts,
    init = init,
    methods = methods,
})

AVMRuntime.ObjectTraits = AVMClass.traitsOf(AVMNatives.Object)
-- the methods are of the prototype, not of the objects: a plain object can have a field of the
-- same name
AVMRuntime.ObjectTraits.kinds = {}

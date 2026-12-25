-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Properties of any object by a name that is only known when the code runs, or when nothing told
-- the compiler what the object is. Part of AVMRuntime (avm/runtime.lua).
local rawget, rawset, type, getmetatable = rawget, rawset, type, getmetatable

local NULL = AVMValues.NULL
local text = AVMValues.text

local keyIn, isIndex

-- The key of `name` in an object of no special class: its text. For any object it is keyIn, below.
function AVMRuntime.keyOf(name)
    if type(name) == "string" then
        return name
    end
    return text(name)
end

-- Reading and writing. A NULL has a metatable that throws (avm/values.lua), so only nil, that has
-- none, is looked for here.

-- A field of `object` as it is kept: a method comes as a Lua function.
function AVMRuntime.getRaw(object, name)
    local traits = getmetatable(object)
    if type(name) == "number" and traits.isArray then
        return object[name]
    end
    return object[keyIn(traits, name)]
end

-- object[name], as a value a script can have.
function AVMRuntime.getLate(object, name)
    if object == nil then
        AVMRuntime.throwNull(name)
    end
    local traits = getmetatable(object)
    local value = object[keyIn(traits, name)]
    if type(value) == "function" then
        return AVMRuntime.bind(object, keyIn(traits, name))
    end
    return value
end

-- The same with a number.
function AVMRuntime.getIndex(object, index)
    local traits = getmetatable(object)
    if not traits then
        AVMRuntime.throwNull(index)
    end
    if traits.isArray then
        return object[index]
    end
    if traits.getAt then
        return traits.getAt(object, index)
    end
    return object[keyIn(traits, index)]
end

function AVMRuntime.setLate(object, name, value)
    local traits = getmetatable(object)
    if not traits then
        AVMRuntime.throwNull(name)
    end
    name = keyIn(traits, name)
    if traits.isArray and type(name) == "number" then
        AVMRuntime.setIndex(object, name, value)
        return
    end
    AVMRuntime.set(object, name, value)
end

function AVMRuntime.setIndex(object, index, value)
    local traits = getmetatable(object)
    if not traits then
        AVMRuntime.throwNull(index)
    end

    -- an object of a class of the player, or a plain one
    if not traits.isArray then
        if traits.setAt and type(index) == "number" then
            traits.setAt(object, index, value)
            return
        end
        AVMRuntime.set(object, keyIn(traits, index), value)
        return
    end

    -- an array, or a Vector, which converts to its type
    local convert = traits.convert
    if convert then
        value = convert(value)
    end
    object[index] = value
    if index >= object.length then
        object.length = index + 1
    end
end

-- object.name = value, converted to the type of the slot when it has one.
function AVMRuntime.set(object, name, value)
    local traits = getmetatable(object)
    if not traits then
        AVMRuntime.throwNull(name)
    end
    local converters = traits.coerce
    local convert = converters and converters[name]
    if convert then
        value = convert(value)
    elseif traits.isArray and name == "length" then
        AVMArray.setLength(object, value)
        return
    elseif traits.isXML then
        AVMXML.set(object, name, value)
        return
    end
    object[name] = value
end

function AVMRuntime.getLength(object)
    if type(object) == "string" then
        return AVMString.length(object)
    end
    return object.length
end

-- `name in object`, and the hasOwnProperty of a class. That of its objects, which leaves out what
-- comes from a prototype, is in avm/classes/object.lua.
function AVMRuntime.hasProperty(object, name)
    if object == nil or object == NULL then
        AVMRuntime.throwNull(name)
    end
    local traits = getmetatable(object)
    if type(object) ~= "table" then
        return object[name] ~= nil
    end
    name = keyIn(traits, name)
    if rawget(object, name) ~= nil or (traits.kinds and traits.kinds[name]) then
        return true
    end
    return object[name] ~= nil
end

-- `delete object[name]`: answers whether it could. What the class has can not be deleted.
function AVMRuntime.delete(object, name)
    local traits = getmetatable(object)
    if not traits then
        AVMRuntime.throwNull(name)
    end
    if traits.isXML then
        return AVMXML.delete(object, name)
    end
    name = keyIn(traits, name)
    if traits.kinds[name] then
        return false
    end
    rawset(object, name, nil)
    return true
end

-- super.name, slots by their number, and XML.

function AVMRuntime.getSuper(super, object, name)
    local getter = super.getters[name]
    if getter then
        return getter(object)
    end
    local method = super.methods[name]
    if type(method) == "function" then
        return AVMRuntime.functionOf(method, object)
    end
    return object[name]
end

function AVMRuntime.setSuper(super, object, name, value)
    local setter = super.setters[name]
    if setter then
        setter(object, value)
    else
        AVMRuntime.set(object, name, value)
    end
end

function AVMRuntime.getSlot(object, slot)
    local name = getmetatable(object).slotNames[slot]
    return object[name]
end

function AVMRuntime.setSlot(object, slot, value)
    AVMRuntime.set(object, getmetatable(object).slotNames[slot], value)
end

function AVMRuntime.getAttribute(object, name)
    return AVMXML.attribute(object, name)
end

function AVMRuntime.setAttribute(object, name, value)
    AVMXML.setAttribute(object, name, value)
end

function AVMRuntime.descendants(object, name, isAttribute)
    return AVMXML.descendants(object, name, isAttribute)
end

function AVMRuntime.escapeXML(value, isAttribute)
    return AVMXML.escape(value, isAttribute)
end

-- The key of `name` in an object of `traits`. An array has numbers as keys, only a Dictionary can
-- have objects, and anything else has their text.
function keyIn(traits, name)
    local kind = type(name)
    if kind == "string" then
        if traits.isArray and isIndex(name) then
            return tonumber(name)
        end
        return name
    end
    if kind == "number" and traits.isArray then
        return name
    end
    if kind == "table" and traits.isDictionary and name ~= NULL then
        return name
    end
    return text(name)
end

function isIndex(name)
    return name:find("^%d+$") ~= nil
end

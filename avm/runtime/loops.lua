-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- for..in and for each..in, as avm/emit/iterate.lua writes them. Part of AVMRuntime
-- (avm/runtime.lua).
local rawget, type, getmetatable = rawget, type, getmetatable

local NULL = AVMValues.NULL

local HIDDEN_PREFIX = AVMValues.HIDDEN_PREFIX

local iteratorOf, namesOf

-- Moves a loop over `object` one item on: the object, the position and whether there is one. The
-- position of an array is a number, one more than its index, while it is in the indices; then, and
-- for anything else, a list of the names it had when the loop got there, so that it can delete them.
function AVMRuntime.nextItem(object, position)
    if object == nil or object == NULL or type(object) ~= "table" then
        return NULL, 0, false
    end

    -- an array: the next index with a value, as its holes are not items
    local traits = getmetatable(object)
    if traits.isArray and type(position) == "number" then
        local length = object.length
        position = position + 1
        while position <= length and object[position - 1] == nil do
            position = position + 1
        end
        if position <= length then
            return object, position, true
        end
        -- and then the ones that are not indices, as in `list.name = value`
        position = namesOf(object, traits)
        if not position then
            return NULL, 0, false
        end
    end

    -- anything else: the next of its names that was not deleted meanwhile
    if position == 0 then
        position = iteratorOf(object, traits)
    end
    local names, at = position.names, position.at + 1
    while names[at] ~= nil do
        if position.areNotFields or rawget(object, names[at]) ~= nil then
            position.at = at
            return object, position, true
        end
        at = at + 1
    end
    return NULL, 0, false
end

-- What for..in gives at a position, and what for each..in does.
function AVMRuntime.itemName(position)
    if type(position) == "number" then
        return position - 1
    end
    return position.names[position.at]
end

function AVMRuntime.itemValue(object, position)
    if type(position) == "number" then
        return object[position - 1]
    end
    if position.values then
        return position.values[position.at]
    end
    return object[position.names[position.at]]
end

-- The position a loop over an object starts from: { names, at }, and for XML also the `values` and
-- areNotFields, for names that are not fields of the object.
function iteratorOf(object, traits)
    if traits.isXML then
        return AVMXML.iterator(object)
    end
    local names, count = {}, 0
    local kinds = traits.kinds
    for name in next, object do
        local isHidden = type(name) == "string" and name:sub(1, #HIDDEN_PREFIX) == HIDDEN_PREFIX
        if not kinds[name] and not isHidden then
            count = count + 1
            names[count] = name
        end
    end
    return { names = names, at = 0 }
end

-- The names of an array that are not indices, nil for none, which is the usual. `length` is a plain
-- field of it, and what its class declares, as the `fixed` of a Vector, is not listed either.
function namesOf(array, traits)
    local names, kinds = nil, traits.kinds
    for name in next, array do
        if type(name) == "string" and name ~= "length" and not kinds[name]
            and name:sub(1, #HIDDEN_PREFIX) ~= HIDDEN_PREFIX then
            names = names or {}
            names[#names + 1] = name
        end
    end
    return names and { names = names, at = 0 }
end

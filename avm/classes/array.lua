-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Array of ActionScript: items from [0] on, and `length`, a plain field, as an array can have
-- holes. LuaJIT keeps item 0 next to the others.
--
-- AVMArray is also what the rest of the program makes arrays with. Its `methods` are the ones of
-- Vector too (avm/classes/vector.lua), whose traits have a `convert` for the items.
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Array.html
AVMArray = {}

local text, int = AVMValues.text, AVMValues.int
local NULL = AVMValues.NULL

local methods = {}

local make, position, anyAnswers

-- A new Array with the items of a Lua list.
function AVMArray.of(list, count)
    count = count or #list
    local array = setmetatable({}, AVMRuntime.ArrayTraits)
    for i = 1, count do
        array[i - 1] = list[i]
    end
    array.length = count
    return array
end

function AVMArray.empty()
    return setmetatable({ length = 0 }, AVMRuntime.ArrayTraits)
end

-- The items as many values.
function AVMArray.values(array)
    return unpack(array, 0, array.length - 1)
end

function AVMArray.setLength(array, length)
    length = int(length)
    for i = array.length - 1, length, -1 do
        array[i] = nil
    end
    array.length = length
end

-- The `allocate` of Array and Vector, for `length` to be there before anything is put in: it is not
-- a slot. A plain Array goes through `make` and never comes here; one of a class of a script that
-- extends Array does.
function AVMArray.setNoItems(array)
    rawset(array, "length", 0)
end

function methods.push(this, ...)
    local length = this.length
    local count = select("#", ...)
    local convert = getmetatable(this).convert

    -- nearly every call has one argument, and needs no `select`
    if count == 1 then
        local value = ...
        if convert then
            value = convert(value)
        end
        this[length] = value
        this.length = length + 1
        return length + 1
    end

    for i = 1, count do
        local value = select(i, ...)
        if convert then
            value = convert(value)
        end
        this[length + i - 1] = value
    end
    this.length = length + count
    return length + count
end

function methods.pop(this)
    local last = this.length - 1
    if last < 0 then
        return nil
    end
    local value = this[last]
    this[last] = nil
    this.length = last
    return value
end

function methods.shift(this)
    local length = this.length
    if length == 0 then
        return nil
    end
    local value = this[0]
    for i = 1, length - 1 do
        this[i - 1] = this[i]
    end
    this[length - 1] = nil
    this.length = length - 1
    return value
end

function methods.unshift(this, ...)
    local count, length = select("#", ...), this.length
    for i = length - 1, 0, -1 do
        this[i + count] = this[i]
    end
    for i = 1, count do
        this[i - 1] = (select(i, ...))
    end
    this.length = length + count
    return length + count
end

function methods.insertAt(this, index, value)
    methods.splice(this, index, 0, value)
end

function methods.removeAt(this, index)
    return methods.splice(this, index, 1)[0]
end

function methods.slice(this, from, to)
    local length = this.length
    local first = from == nil and 0 or position(from, length)
    local last = to == nil and length or position(to, length)

    local result = setmetatable({ length = 0 }, getmetatable(this))
    for i = first, last - 1 do
        result[i - first] = this[i]
    end
    result.length = math.max(0, last - first)
    return result
end

function methods.splice(this, from, count, ...)
    local length = this.length
    local first = position(from, length)
    local rest = length - first
    if count == nil then
        count = rest
    else
        count = math.max(0, math.min(int(count), rest))
    end
    local added = select("#", ...)

    -- what goes out
    local removed = setmetatable({ length = count }, getmetatable(this))
    for i = 0, count - 1 do
        removed[i] = this[first + i]
    end

    -- move the end of the array, from the side that writes over nothing
    local shift = added - count
    if shift < 0 then
        for i = first + count, length - 1 do
            this[i + shift] = this[i]
        end
        for i = length + shift, length - 1 do
            this[i] = nil
        end
    elseif shift > 0 then
        for i = length - 1, first + count, -1 do
            this[i + shift] = this[i]
        end
    end

    -- what comes in
    for i = 1, added do
        this[first + i - 1] = (select(i, ...))
    end
    this.length = length + shift
    return removed
end

-- An argument that is an array adds its items, and any other adds itself.
function methods.concat(this, ...)
    local result = methods.slice(this)
    for i = 1, select("#", ...) do
        local value = select(i, ...)
        local length = result.length
        if AVMValues.isObject(value) and getmetatable(value).isArray then
            for k = 0, value.length - 1 do
                result[length + k] = value[k]
            end
            result.length = length + value.length
        else
            result[length] = value
            result.length = length + 1
        end
    end
    return result
end

function methods.join(this, separator)
    separator = separator == nil and "," or text(separator)
    local parts = {}
    for i = 0, this.length - 1 do
        local item = this[i]
        if item == nil or item == NULL then
            parts[i + 1] = ""
        else
            parts[i + 1] = text(item)
        end
    end
    return table.concat(parts, separator)
end

function methods.toString(this)
    return methods.join(this)
end

methods.toLocaleString = methods.toString

function methods.indexOf(this, value, from)
    for i = position(from or 0, this.length), this.length - 1 do
        if this[i] == value then
            return i
        end
    end
    return -1
end

function methods.lastIndexOf(this, value, from)
    local start = this.length - 1
    if from ~= nil and int(from) < start then
        start = int(from)
        if start < 0 then
            start = this.length + start
        end
    end
    for i = start, 0, -1 do
        if this[i] == value then
            return i
        end
    end
    return -1
end

function methods.reverse(this)
    local last = this.length - 1
    for i = 0, math.floor((last - 1) / 2) do
        this[i], this[last - i] = this[last - i], this[i]
    end
    return this
end

-- The functions given to the ones below are called with (item, index, array), and `receiver` as
-- their `this`.

function methods.forEach(this, fn, receiver)
    for i = 0, this.length - 1 do
        fn(receiver, this[i], i, this)
    end
end

function methods.map(this, fn, receiver)
    local result = setmetatable({ length = this.length }, getmetatable(this))
    for i = 0, this.length - 1 do
        result[i] = fn(receiver, this[i], i, this)
    end
    return result
end

function methods.filter(this, fn, receiver)
    local result = setmetatable({ length = 0 }, getmetatable(this))
    for i = 0, this.length - 1 do
        if AVMValues.truthy(fn(receiver, this[i], i, this)) then
            result[result.length] = this[i]
            result.length = result.length + 1
        end
    end
    return result
end

function methods.some(this, fn, receiver)
    return anyAnswers(this, fn, receiver, true)
end

function methods.every(this, fn, receiver)
    return not anyAnswers(this, fn, receiver, false)
end

methods.sort = AVMArraySort.sort
methods.sortOn = AVMArraySort.sortOn

-- An index that can be negative (from the end), inside the array.
function position(index, length)
    index = int(index)
    if index < 0 then
        return math.max(0, length + index)
    end
    return math.min(index, length)
end

-- Whether the function answers `wanted` for some item; it is not called for the ones after it.
function anyAnswers(array, fn, receiver, wanted)
    for i = 0, array.length - 1 do
        if AVMValues.truthy(fn(receiver, array[i], i, array)) == wanted then
            return true
        end
    end
    return false
end

-- new Array(5) has 5 holes; any other arguments are the items.
function make(...)
    local first = ...
    if select("#", ...) == 1 and type(first) == "number" then
        return setmetatable({ length = int(first) }, AVMRuntime.ArrayTraits)
    end
    return AVMRuntime.arrayOf(...)
end

AVMArray.methods = methods

local ArrayClass = AVMNatives.define({
    name = "Array",
    isArray = true,
    make = make,
    call = AVMClass.construct,
    allocate = AVMArray.setNoItems,
    init = AVMArray.setNoItems, -- what super() calls
    methods = methods,
    statics = AVMArraySort.OPTIONS,
})

AVMRuntime.ArrayTraits = AVMClass.traitsOf(ArrayClass)

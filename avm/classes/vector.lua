-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Vector.<T> of ActionScript: an Array (avm/classes/array.lua) whose items are all converted to T.
-- There is a class for each T, made the first time it is named.
--
-- The traits of each one have two fields more than the ones of other classes:
--   convert       what converts a value to T, nil for Vector.<*>
--   itemDefault   what the items start as: 0 for int, null for a class, nil for Vector.<*>
-- and the traits of T have the class of Vector.<T> in `vectorClass`, for it to go away with T.
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Vector.html
AVMVector = {}

local NULL = AVMValues.NULL

local anyVector = nil -- the class of Vector.<*>
local VectorClass -- what all of them extend

local init, convertArray, nameOf

-- The class Vector.<T>, by the class object of T.
function AVMVector.of(itemClass)
    local key = AVMValues.isObject(itemClass) and itemClass or false
    local itemTraits = key and AVMClass.traitsOf(key)
    local known = anyVector
    if key then
        known = rawget(itemTraits, "vectorClass")
    end
    if known then
        return known
    end

    local class = AVMClass.define({
        name = "Vector.<" .. nameOf(key) .. ">",
        uri = "__AS3__.vec",
        super = VectorClass,
        init = init,
        call = convertArray,
    })
    if key then
        local traits, itemName = AVMClass.traitsOf(class), itemTraits.name
        traits.convert = AVMClass.converterTo(itemName)
        traits.itemDefault = AVMClass.defaultOf(itemName)
        itemTraits.vectorClass = class
    else
        anyVector = class
    end
    return class
end

-- The same by the multiname of T, as a type is written in a file.
function AVMVector.classOf(domain, multiname)
    if AVMClass.isAnyType(multiname) then
        return AVMVector.of(nil)
    end
    return AVMVector.of(domain:value(multiname))
end

-- new Vector.<T>(length, fixed): the items start as the default of T.
function init(this, length, isFixed)
    local traits = getmetatable(this)
    length = length and AVMValues.int(length) or 0
    for i = 0, length - 1 do
        this[i] = traits.itemDefault
    end
    this.length = length
    this.fixed = isFixed == true
end

-- Vector.<T>(array). One that is already a Vector.<T> comes back as it is.
function convertArray(class, array)
    local traits = AVMClass.traitsOf(class)
    if array == nil or array == NULL or getmetatable(array) == traits then
        return array
    end
    local vector = AVMClass.construct(class)
    for i = 0, array.length - 1 do
        AVMRuntime.setIndex(vector, i, array[i])
    end
    return vector
end

function nameOf(class)
    return class and AVMClass.qualifiedName(AVMClass.traitsOf(class)) or "*"
end

-- Nothing is made of this class itself.
VectorClass = AVMNatives.define({
    name = "Vector",
    uri = "__AS3__.vec",
    isArray = true,
    allocate = AVMArray.setNoItems,
    methods = AVMArray.methods,
    slots = { fixed = { "Boolean", false } },
})

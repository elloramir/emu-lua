-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The sorting of Array and Vector: by a function of the script, by the options of Array.sort, or by
-- the fields of the items (sortOn).
--
-- A `compare` here is a function(a, b) that answers a negative number when `a` goes before `b`, 0
-- when they are the same and a positive one otherwise. That number is the `order` of the two.
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Array.html#sort()
AVMArraySort = {}

-- The options of sort and sortOn, bits that add up. They are constants of the class Array.
AVMArraySort.OPTIONS = {
    CASEINSENSITIVE    = 1,
    DESCENDING         = 2,
    UNIQUESORT         = 4, -- sorts nothing and answers 0 when two items are the same
    RETURNINDEXEDARRAY = 8, -- sorts nothing and answers the indices in order
    NUMERIC            = 16,
}

local text, int, number = AVMValues.text, AVMValues.int, AVMValues.number
local band = bit.band
local NULL = AVMValues.NULL
local OPTIONS = AVMArraySort.OPTIONS

local compareByScript, compareByOptions, compareByFields, compareTexts, compareNumbers
local sortItems, hasRepeated, indicesOf, mergeSort, mergeRuns

-- sort(), sort(options), sort(compare) or sort(compare, options)
function AVMArraySort.sort(array, first, second)
    if type(first) == "table" and first ~= NULL then
        return sortItems(array, compareByScript(first), second and int(second) or 0)
    end
    local options = 0
    if first ~= nil and first ~= NULL then
        options = int(first)
    end
    return sortItems(array, compareByOptions(options), options)
end

-- sortOn("name", options) or sortOn(["name", "level"], [options, options])
function AVMArraySort.sortOn(array, fields, options)
    local isList = type(fields) == "table" and getmetatable(fields).isArray
    if not isList then
        options = options ~= nil and options ~= NULL and int(options) or 0
        local compare = compareByFields({ text(fields) }, { compareByOptions(options) })
        return sortItems(array, compare, options)
    end

    -- one option for each field, or a number for all of them
    local names, compares = {}, {}
    local mainOptions = 0 -- of the first field: whether to answer indices is said there
    local hasList = type(options) == "table" and options ~= NULL
    for i = 0, fields.length - 1 do
        local fieldOptions = options
        if hasList then
            fieldOptions = options[i]
        end
        fieldOptions = type(fieldOptions) == "number" and int(fieldOptions) or 0
        names[i + 1] = text(fields[i])
        compares[i + 1] = compareByOptions(fieldOptions)
        if i == 0 then
            mainOptions = fieldOptions
        end
    end
    return sortItems(array, compareByFields(names, compares), mainOptions)
end

-- The three makers of a `compare`. Each makes a function, once per sort, that keeps what it was
-- asked to compare by.

function compareByScript(fn)
    return function(a, b)
        return number(fn(nil, a, b))
    end
end

function compareByOptions(options)
    local compareValues = band(options, OPTIONS.NUMERIC) ~= 0 and compareNumbers or compareTexts
    local isDescending = band(options, OPTIONS.DESCENDING) ~= 0
    local ignoresCase = band(options, OPTIONS.CASEINSENSITIVE) ~= 0
    return function(a, b)
        if ignoresCase then
            a, b = text(a):lower(), text(b):lower()
        end
        local order = compareValues(a, b)
        return isDescending and -order or order
    end
end

-- The first field whose values are not the same decides.
function compareByFields(names, compares)
    return function(a, b)
        for i, name in ipairs(names) do
            local order = compares[i](a[name], b[name])
            if order ~= 0 then
                return order
            end
        end
        return 0
    end
end

function compareTexts(a, b)
    a, b = text(a), text(b)
    if a == b then
        return 0
    end
    return a < b and -1 or 1
end

function compareNumbers(a, b)
    a, b = number(a), number(b)
    if a < b then
        return -1
    end
    return a > b and 1 or 0
end

-- Sorts the array in place and answers it, unless the options ask for something else.
function sortItems(array, compare, options)
    -- the holes are left out here, and so go to the end
    local items = {}
    for i = 0, array.length - 1 do
        if array[i] ~= nil then
            items[#items + 1] = { value = array[i], index = i }
        end
    end
    mergeSort(items, compare)

    if band(options, OPTIONS.UNIQUESORT) ~= 0 and hasRepeated(items, compare) then
        return 0
    end
    if band(options, OPTIONS.RETURNINDEXEDARRAY) ~= 0 then
        return indicesOf(items)
    end
    for i = 0, array.length - 1 do
        local item = items[i + 1]
        array[i] = item and item.value
    end
    return array
end

function hasRepeated(sorted, compare)
    for i = 2, #sorted do
        if compare(sorted[i - 1].value, sorted[i].value) == 0 then
            return true
        end
    end
    return false
end

function indicesOf(items)
    local indices = AVMArray.empty()
    for i, item in ipairs(items) do
        indices[i - 1] = item.index
    end
    indices.length = #items
    return indices
end

-- A merge sort from the bottom up: runs of 1 item are merged in runs of 2, those in runs of 4...
-- table.sort can not be used here: it fails when the answers of `compare` contradict each other,
-- which happens with functions of scripts, and it does not keep equal items in the order they were.
-- https://en.wikipedia.org/wiki/Merge_sort#Bottom-up_implementation
function mergeSort(items, compare)
    local count = #items
    local source, target = items, {}
    local width = 1
    while width < count do
        for start = 1, count, width * 2 do
            local middle = math.min(start + width, count + 1)
            local stop = math.min(start + width * 2, count + 1)
            mergeRuns(source, target, compare, start, middle, stop)
        end
        source, target = target, source
        width = width * 2
    end

    -- the last pass may have written to the other table
    if source ~= items then
        for i = 1, count do
            items[i] = source[i]
        end
    end
end

-- Merges two sorted runs of `source` that are side by side, [start, middle) and [middle, stop),
-- into the same place of `target`.
function mergeRuns(source, target, compare, start, middle, stop)
    local left, right = start, middle
    for k = start, stop - 1 do
        local takesLeft = left < middle and (right >= stop
            or compare(source[left].value, source[right].value) <= 0)
        if takesLeft then
            target[k] = source[left]
            left = left + 1
        else
            target[k] = source[right]
            right = right + 1
        end
    end
end

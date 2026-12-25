-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- JSON of ActionScript: texts to its objects and arrays and back. AVMJson is the same for the rest
-- of the program.
-- References: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/JSON.html
-- and https://www.json.org/json-en.html (the grammar)
AVMJson = {}

local NULL = AVMValues.NULL
local text = AVMValues.text
local HIDDEN_PREFIX = AVMValues.HIDDEN_PREFIX
local byte, sub, find = string.byte, string.sub, string.find

local MAX_INDENT = 10 -- spaces

local UNESCAPED = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
local ESCAPED = {
    ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t",
    ['"'] = '\\"', ["\\"] = "\\\\",
}

local OPEN_OBJECT, OPEN_ARRAY, QUOTE = byte("{"), byte("["), byte('"')

local statics = {}

local readValue, readObject, readArray, readWord, readString, unescape, joinHalves, unescapeOne
local afterSpaces, fail, revive
local write, writeArray, writeObject, writeString, escape, keysOf, isTextBefore
local breakLine

-- The value a text is. One that is not JSON, or is empty, throws a SyntaxError.
function AVMJson.parse(source, reviver)
    local value, at = readValue(source, afterSpaces(source, 1))
    if afterSpaces(source, at) <= #source then
        fail()
    end
    if reviver ~= nil and reviver ~= NULL then
        value = revive(reviver, AVMClass.construct(AVMNatives.Object), "", value)
    end
    return value
end

-- `space` is what each level is indented with, or how many spaces; without it all is in one line.
function AVMJson.stringify(value, replacer, space)
    local indent = ""
    if type(space) == "number" then
        indent = (" "):rep(math.min(MAX_INDENT, space))
    elseif type(space) == "string" then
        indent = space
    end
    local output = {
        parts = {}, -- the pieces of the text, joined at the end
        replacer = replacer ~= NULL and replacer or nil,
        indent = indent,
    }
    write(output, value, "", "")
    return table.concat(output.parts)
end

function statics.parse(_, source, reviver)
    return AVMJson.parse(text(source), reviver)
end

function statics.stringify(_, value, replacer, space)
    return AVMJson.stringify(value, replacer, space)
end

-- Reading. Each function takes the position where its piece starts, and answers the value and the
-- position after it.

function readValue(source, at)
    local first = byte(source, at)
    if first == QUOTE then
        return readString(source, at)
    elseif first == OPEN_OBJECT then
        return readObject(source, at)
    elseif first == OPEN_ARRAY then
        return readArray(source, at)
    end
    return readWord(source, at)
end

function readObject(source, at)
    local object = setmetatable({}, AVMRuntime.ObjectTraits)
    at = afterSpaces(source, at + 1)
    if sub(source, at, at) == "}" then
        return object, at + 1
    end
    while true do
        -- "key": value
        if byte(source, at) ~= QUOTE then
            fail()
        end
        local key, value
        key, at = readString(source, at)
        at = afterSpaces(source, at)
        if sub(source, at, at) ~= ":" then
            fail()
        end
        value, at = readValue(source, afterSpaces(source, at + 1))
        object[key] = value

        at = afterSpaces(source, at)
        local separator = sub(source, at, at)
        if separator == "}" then
            return object, at + 1
        elseif separator ~= "," then
            fail()
        end
        at = afterSpaces(source, at + 1)
    end
end

function readArray(source, at)
    local array, count = AVMArray.empty(), 0
    at = afterSpaces(source, at + 1)
    if sub(source, at, at) == "]" then
        return array, at + 1
    end
    while true do
        array[count], at = readValue(source, at)
        count = count + 1

        at = afterSpaces(source, at)
        local separator = sub(source, at, at)
        if separator == "]" then
            array.length = count
            return array, at + 1
        elseif separator ~= "," then
            fail()
        end
        at = afterSpaces(source, at + 1)
    end
end

-- A number, true, false or null.
function readWord(source, at)
    local _, last = find(source, "^-?%d+%.?%d*[eE]?[+-]?%d*", at)
    if last then
        return tonumber(sub(source, at, last)) or fail(), last + 1
    end
    if sub(source, at, at + 3) == "true" then
        return true, at + 4
    elseif sub(source, at, at + 4) == "false" then
        return false, at + 5
    elseif sub(source, at, at + 3) == "null" then
        return NULL, at + 4
    end
    fail()
end

function readString(source, at)
    local start, hasEscapes = at + 1, false
    at = start
    while true do
        local stop = find(source, '["\\]', at)
        if not stop then
            fail()
        end
        if byte(source, stop) == QUOTE then
            local value = sub(source, start, stop - 1)
            return hasEscapes and unescape(value) or value, stop + 1
        end
        -- a \, and the character after it, which can be a quote
        hasEscapes = true
        at = stop + 2
    end
end

function unescape(value)
    -- a character out of the basic plane comes as two halves: \ud83d\ude00
    value = value:gsub("\\u([dD][89abAB]%x%x)\\u([dD][c-fC-F]%x%x)", joinHalves)
    return (value:gsub("\\(u?)(.)(%x?%x?%x?)", unescapeOne))
end

-- https://en.wikipedia.org/wiki/UTF-16#Code_points_from_U+010000_to_U+10FFFF
function joinHalves(high, low)
    high, low = tonumber(high, 16) - 0xd800, tonumber(low, 16) - 0xdc00
    return utf8.char(0x10000 + high * 1024 + low)
end

-- \u00e9 comes as "u", "0" and "0e9", and \n as "", "n" and the digits that happen to follow it.
function unescapeOne(mark, character, digits)
    if mark == "u" then
        return utf8.char(tonumber(character .. digits, 16) or 0xfffd)
    end
    return (UNESCAPED[character] or character) .. digits
end

function afterSpaces(source, at)
    return find(source, "[^ \n\r\t]", at) or #source + 1
end

function fail()
    AVMRuntime.throw("SyntaxError", 1132, "Invalid JSON parse input.")
end

-- Replaces every value with what the reviver answers for it, the innermost first.
function revive(reviver, holder, key, value)
    if AVMValues.isObject(value) then
        local object, position, isThere = value, 0, nil
        while true do
            object, position, isThere = AVMRuntime.nextItem(object, position)
            if not isThere then
                break
            end
            local name = AVMRuntime.itemName(position)
            local item = AVMRuntime.itemValue(object, position)
            AVMRuntime.setLate(value, name, revive(reviver, value, name, item))
        end
    end
    return reviver(holder, key, value)
end

-- Writing. `margin` is the indentation of the line where the value starts, and `key` is what the
-- object or array that has the value calls it.

function write(output, value, margin, key)
    -- the script can put something else in its place
    if AVMValues.isObject(value) and value.toJSON ~= nil then
        value = value:toJSON(key)
    end
    local replacer = output.replacer
    if AVMValues.isFunction(replacer) then
        value = replacer(nil, key, value)
    end

    local kind = type(value)
    local written
    if value == nil or value == NULL or AVMValues.isFunction(value) then
        written = "null"
    elseif kind == "string" then
        written = writeString(value)
    elseif kind == "boolean" then
        written = tostring(value)
    elseif kind == "number" then
        written = AVMValues.isFinite(value) and text(value) or "null"
    elseif getmetatable(value).isArray then
        return writeArray(output, value, margin)
    else
        return writeObject(output, value, margin)
    end
    output.parts[#output.parts + 1] = written
end

function writeArray(output, array, margin)
    local parts, inner = output.parts, margin .. output.indent
    parts[#parts + 1] = "["
    for i = 0, array.length - 1 do
        if i > 0 then
            parts[#parts + 1] = ","
        end
        breakLine(output, inner)
        write(output, array[i], inner, text(i))
    end
    if array.length > 0 then
        breakLine(output, margin)
    end
    parts[#parts + 1] = "]"
end

function writeObject(output, object, margin)
    local parts, inner = output.parts, margin .. output.indent
    local colon = output.indent ~= "" and ": " or ":"
    local count = 0
    parts[#parts + 1] = "{"
    for _, name in ipairs(keysOf(object)) do
        local item = object[name]
        if item ~= nil and not AVMValues.isFunction(item) then
            if count > 0 then
                parts[#parts + 1] = ","
            end
            breakLine(output, inner)
            parts[#parts + 1] = writeString(text(name))
            parts[#parts + 1] = colon
            write(output, item, inner, name)
            count = count + 1
        end
    end
    if count > 0 then
        breakLine(output, margin)
    end
    parts[#parts + 1] = "}"
end

function writeString(value)
    return '"' .. value:gsub('[%c"\\]', escape) .. '"'
end

function escape(character)
    return ESCAPED[character] or ("\\u%04x"):format(byte(character))
end

-- The variables of an object, its own and the ones of its class, in the order of their names: the
-- order of `pairs` is not the same each time. What starts with "__" is the
-- player's own.
function keysOf(object)
    local names = {}
    for name in pairs(object) do
        if type(name) ~= "string" or sub(name, 1, #HIDDEN_PREFIX) ~= HIDDEN_PREFIX then
            names[#names + 1] = name
        end
    end
    table.sort(names, isTextBefore)
    return names
end

function isTextBefore(a, b)
    return tostring(a) < tostring(b)
end

function breakLine(output, margin)
    if output.indent ~= "" then
        output.parts[#output.parts + 1] = "\n" .. margin
    end
end

AVMNatives.define({
    name = "JSON",
    statics = statics,
})

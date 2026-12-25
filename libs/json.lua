-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Minimal JSON: Json.decode(text) -> value, Json.encode(value) -> text.
-- The decoder trusts the server. It raises an error when it can not go on, but does not validate:
-- what comes after the value is ignored, and so is a missing opening quote of a key.
Json = {}

-- character after the backslash -> what it stands for. The others stand for themselves.
local UNESCAPED = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local ESCAPED = {
    ["\b"] = "\\b",
    ["\f"] = "\\f",
    ["\n"] = "\\n",
    ["\r"] = "\\r",
    ["\t"] = "\\t",
    ["\""] = "\\\"",
    ["\\"] = "\\\\",
}

-- Looser than JSON: it also takes what tonumber refuses ("1e", "1-2"), and that is read as nil.
local NUMBER = "^-?%d+%.?%d*[eE]?[+-]?%d*"

local readValue, readObject, readArray, readString, readEscape, readNumber, skipSpaces
local encodeArray, encodeObject, sortedKeys, encodeString, escapeCharacter

-- null is nil: a key with it is absent from its object, and an array closes the gap it leaves.
function Json.decode(text)
    local value = readValue(text, 1)
    return value
end

-- A table with something at 1, or empty, is written as an array, the rest as objects with sorted
-- keys, so the output is stable. nil is an error; NaN and infinity give invalid JSON.
function Json.encode(value)
    local kind = type(value)
    if kind == "number" then
        return string.format("%.14g", value)
    elseif kind == "boolean" then
        return tostring(value)
    elseif kind == "string" then
        return encodeString(value)
    elseif kind == "table" then
        if #value > 0 or next(value) == nil then
            return encodeArray(value)
        end
        return encodeObject(value)
    end
    error("cannot encode a " .. kind)
end

-- The read functions take the position where to start and return what they read and the position
-- after it.

function readValue(text, at)
    at = skipSpaces(text, at)
    local first = text:sub(at, at)

    if first == "{" then
        return readObject(text, at)
    elseif first == "[" then
        return readArray(text, at)
    elseif first == '"' then
        return readString(text, at)
    elseif text:find("^true", at) then
        return true, at + 4
    elseif text:find("^false", at) then
        return false, at + 5
    elseif text:find("^null", at) then
        return nil, at + 4
    end
    return readNumber(text, at)
end

function readObject(text, at)
    local object = {}
    at = skipSpaces(text, at + 1)
    if text:sub(at, at) == "}" then
        return object, at + 1
    end

    while true do
        -- key
        local key, value
        at = skipSpaces(text, at)
        key, at = readString(text, at)
        at = skipSpaces(text, at)
        if text:sub(at, at) ~= ":" then
            error("expected ':' at " .. at)
        end

        -- value
        value, at = readValue(text, at + 1)
        object[key] = value

        -- another pair or the end
        at = skipSpaces(text, at)
        local separator = text:sub(at, at)
        if separator == "}" then
            return object, at + 1
        end
        if separator ~= "," then
            error("expected ',' at " .. at)
        end
        at = at + 1
    end
end

function readArray(text, at)
    local array = {}
    at = skipSpaces(text, at + 1)
    if text:sub(at, at) == "]" then
        return array, at + 1
    end

    while true do
        local value
        value, at = readValue(text, at)
        array[#array + 1] = value

        -- another value or the end
        at = skipSpaces(text, at)
        local separator = text:sub(at, at)
        if separator == "]" then
            return array, at + 1
        end
        if separator ~= "," then
            error("expected ',' at " .. at)
        end
        at = at + 1
    end
end

-- `at` is the opening quote, which is not checked.
function readString(text, at)
    local pieces = {}
    at = at + 1

    while true do
        local character = text:sub(at, at)
        if character == "" then
            error("unterminated string")
        end
        if character == '"' then
            return table.concat(pieces), at + 1
        end

        if character == "\\" then
            pieces[#pieces + 1], at = readEscape(text, at)
        else
            pieces[#pieces + 1] = character
            at = at + 1
        end
    end
end

-- `at` is the backslash. A character written as two \u (a surrogate pair) comes out as two.
-- Needs the global `utf8`, which only the main thread loads.
function readEscape(text, at)
    local escape = text:sub(at + 1, at + 1)
    if escape == "u" then
        local code = tonumber(text:sub(at + 2, at + 5), 16)
        return utf8.char(code), at + 6
    end
    return UNESCAPED[escape] or escape, at + 2
end

function readNumber(text, at)
    local digits = text:match(NUMBER, at)
    if not digits then
        error("unexpected character at " .. at)
    end
    return tonumber(digits), at + #digits
end

function skipSpaces(text, at)
    return text:find("[^ \t\r\n]", at) or #text + 1
end

function encodeArray(array)
    local items = {}
    for i, item in ipairs(array) do
        items[i] = Json.encode(item)
    end
    return "[" .. table.concat(items, ",") .. "]"
end

function encodeObject(object)
    local pairsOut = {}
    for i, key in ipairs(sortedKeys(object)) do
        -- the key became text: one that is not there as text was a number
        local value = object[key]
        if value == nil then
            value = object[tonumber(key)]
        end
        pairsOut[i] = Json.encode(key) .. ":" .. Json.encode(value)
    end
    return "{" .. table.concat(pairsOut, ",") .. "}"
end

-- The keys as text, in alphabetical order.
function sortedKeys(object)
    local keys = {}
    for key in pairs(object) do
        keys[#keys + 1] = tostring(key)
    end
    table.sort(keys)
    return keys
end

function encodeString(text)
    local escaped = text:gsub('[%c"\\]', escapeCharacter)
    return '"' .. escaped .. '"'
end

function escapeCharacter(character)
    return ESCAPED[character] or string.format("\\u%04x", character:byte())
end

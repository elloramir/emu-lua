-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- String of ActionScript over Lua strings. Its methods go into the `string` table of Lua, where
-- the strings already look for theirs: compiled code writes `s:charAt(0)`. Only `match` is in both
-- languages, and the compiler sends that one to AVMString.match.
--
-- Positions count characters, from 0. A string with only ASCII, which nearly all are, has one byte
-- for each, and goes through byte positions. The others are cut in a list of characters, and the
-- lists are kept (see charactersOf).
--
-- An XML answers to every function of AVMString as if it was its text (avm/classes/xml.lua), so one
-- that is added here also hides the children with its name.
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/String.html
AVMString = {}

local text, int, number = AVMValues.text, AVMValues.int, AVMValues.number
local sub, byte, find = string.sub, string.byte, string.find
local NULL = AVMValues.NULL

local NAN = 0 / 0

-- What of AVMString scripts can call.
local METHOD_NAMES = {
    "charAt", "charCodeAt", "indexOf", "lastIndexOf", "substr", "substring", "slice", "split",
    "replace", "search", "concat", "localeCompare", "toLowerCase", "toUpperCase",
    "toLocaleLowerCase", "toLocaleUpperCase", "toString", "valueOf",
}

local MAX_KEPT = 2000 -- strings in each of the two tables below, which are emptied when full
local SHORT = 64 -- bytes: looking through fewer costs less than keeping the answer

-- string -> the list of its characters, only for the ones that are not ASCII
local characterLists = {}
local listCount = 0

-- whether a long string is all ASCII, so that reading it letter by letter does not look through all
-- of it each time: a packet of a server is read like that
local isAsciiByText = {}
local asciiCount = 0

local methods, statics = {}, {}

local isPlain, charactersOf, charactersBetween, clamp, isRegExp
local replaceText, replaceMatches, callWithMatch, expand, meaningOf
local make, call, accepts

-- How many characters.
function AVMString.length(value)
    if type(value) ~= "string" then
        return value.length
    end
    if isPlain(value) then
        return #value
    end
    return #charactersOf(value)
end

-- The position in characters of a position in bytes (both from 0), and the other way around.
function AVMString.characterIndex(value, byteIndex)
    if isPlain(value) then
        return byteIndex
    end
    local count = 0
    for i = 1, byteIndex do
        -- 10xxxxxx is never the first byte of a character
        if bit.band(byte(value, i), 0xc0) ~= 0x80 then
            count = count + 1
        end
    end
    return count
end

function AVMString.byteIndex(value, index)
    if isPlain(value) then
        return index
    end
    local characters, count = charactersOf(value), 0
    for i = 1, math.min(index, #characters) do
        count = count + #characters[i]
    end
    return count
end

-- s.match(pattern), for any object: only a string has it. What the pattern finds, or all that it
-- finds with the flag g.
function AVMString.match(value, pattern, ...)
    if type(value) ~= "string" then
        return value:match(pattern, ...)
    end
    if not isRegExp(pattern) then
        pattern = AVMRegExp.new(text(pattern), "")
    end
    if not pattern.__isGlobal then
        return pattern:exec(value)
    end

    local found = AVMArray.empty()
    local at = 0
    while at <= #value do
        local first, last = AVMRegExp.find(pattern, value, at)
        if not first then
            break
        end
        found:push(sub(value, first + 1, last))
        at = last > first and last or last + 1
    end
    return found
end

function AVMString.charAt(this, index)
    index = int(index or 0)
    if index < 0 then
        return ""
    end
    if isPlain(this) then
        return sub(this, index + 1, index + 1)
    end
    return charactersOf(this)[index + 1] or ""
end

function AVMString.charCodeAt(this, index)
    local character = AVMString.charAt(this, index)
    if character == "" then
        return NAN
    end
    return #character == 1 and byte(character) or utf8.codepoint(character)
end

function AVMString.indexOf(this, value, from)
    from = clamp(this, from == nil and 0 or int(from))
    local at = find(this, text(value), AVMString.byteIndex(this, from) + 1, true)
    return at and AVMString.characterIndex(this, at - 1) or -1
end

function AVMString.lastIndexOf(this, value, from)
    value = text(value)
    local start = #this - #value -- in bytes
    if from ~= nil then
        local limit = number(from)
        if limit == limit and limit < #this then
            start = math.min(start, AVMString.byteIndex(this, math.max(0, int(limit))))
        end
    end
    for i = start, 0, -1 do
        if sub(this, i + 1, i + #value) == value then
            return AVMString.characterIndex(this, i)
        end
    end
    return -1
end

-- The three ways of taking a part. A negative position counts from the end in `substr` and `slice`,
-- and is 0 in `substring`, which also takes the two in any order.

function AVMString.substr(this, start, count)
    local length = AVMString.length(this)
    start = int(start or 0)
    if start < 0 then
        start = math.max(0, length + start)
    end
    if count == nil or number(count) >= length then
        count = length
    else
        count = int(count)
    end
    if count <= 0 then
        return ""
    end
    return charactersBetween(this, start, start + count)
end

function AVMString.substring(this, from, to)
    from = clamp(this, int(from or 0))
    if to == nil or number(to) == math.huge then -- int(Infinity) is 0
        to = AVMString.length(this)
    else
        to = clamp(this, int(to))
    end
    if from > to then
        from, to = to, from
    end
    return charactersBetween(this, from, to)
end

function AVMString.slice(this, from, to)
    local length = AVMString.length(this)
    from = int(from or 0)
    if to == nil or number(to) > length then
        to = length
    else
        to = int(to)
    end
    if from < 0 then
        from = math.max(0, length + from)
    end
    if to < 0 then
        to = length + to
    end
    return to > from and charactersBetween(this, from, to) or ""
end

function AVMString.split(this, separator, limit)
    limit = limit and limit ~= NULL and int(limit) or 0x7fffffff
    if separator == nil then
        return AVMArray.of({ this })
    end
    if isRegExp(separator) then
        return AVMRegExp.split(separator, this, limit)
    end

    -- "" cuts between all the characters
    separator = text(separator)
    local parts, count = {}, 0
    if separator == "" then
        for i = 0, math.min(limit, AVMString.length(this)) - 1 do
            parts[i + 1] = AVMString.charAt(this, i)
        end
        return AVMArray.of(parts)
    end

    local at = 1
    while count < limit do
        local first, last = find(this, separator, at, true)
        count = count + 1
        if not first then
            parts[count] = sub(this, at)
            break
        end
        parts[count] = sub(this, at, first - 1)
        at = last + 1
    end
    return AVMArray.of(parts, count)
end

-- The replacement is a text, with $1 and the like when the pattern is a RegExp, or a function that
-- gets what was found.
function AVMString.replace(this, pattern, replacement)
    if isRegExp(pattern) then
        return replaceMatches(this, pattern, replacement)
    end
    return replaceText(this, text(pattern), replacement)
end

function AVMString.search(this, pattern)
    if not isRegExp(pattern) then
        return AVMString.indexOf(this, pattern)
    end
    local first = AVMRegExp.find(pattern, this, 0)
    return first and AVMString.characterIndex(this, first) or -1
end

function AVMString.concat(this, ...)
    for i = 1, select("#", ...) do
        this = this .. text((select(i, ...)))
    end
    return this
end

function AVMString.localeCompare(this, other)
    other = text(other)
    if this == other then
        return 0
    end
    return this < other and -1 or 1
end

-- Only the letters of ASCII change.
function AVMString.toLowerCase(this)
    return this:lower()
end

function AVMString.toUpperCase(this)
    return this:upper()
end

AVMString.toLocaleLowerCase = AVMString.toLowerCase
AVMString.toLocaleUpperCase = AVMString.toUpperCase

function AVMString.toString(this)
    return this
end

AVMString.valueOf = AVMString.toString

function statics.fromCharCode(_, ...)
    local characters = {}
    for i = 1, select("#", ...) do
        characters[i] = utf8.char(AVMValues.uint((select(i, ...))) % 65536)
    end
    return table.concat(characters)
end

-- Whether all of it is ASCII.
function isPlain(value)
    if #value <= SHORT then
        return not find(value, "[\128-\255]")
    end
    local known = isAsciiByText[value]
    if known == nil then
        if asciiCount >= MAX_KEPT then
            isAsciiByText = {}
            asciiCount = 0
        end
        known = not find(value, "[\128-\255]")
        isAsciiByText[value] = known
        asciiCount = asciiCount + 1
    end
    return known
end

function charactersOf(value)
    local characters = characterLists[value]
    if characters then
        return characters
    end
    if listCount >= MAX_KEPT then
        characterLists = {}
        listCount = 0
    end

    -- one byte that starts a character, and the ones that go on with it
    characters = {}
    for character in value:gmatch("[%z\1-\127\192-\255][\128-\191]*") do
        characters[#characters + 1] = character
    end
    characterLists[value] = characters
    listCount = listCount + 1
    return characters
end

-- The characters from position `from` up to, but not with, `to`.
function charactersBetween(value, from, to)
    if isPlain(value) then
        return sub(value, from + 1, to)
    end
    local characters = charactersOf(value)
    return table.concat(characters, "", from + 1, math.min(to, #characters))
end

function clamp(value, index)
    return math.max(0, math.min(index, AVMString.length(value)))
end

function isRegExp(value)
    return type(value) == "table" and value ~= NULL and rawget(value, "__isRegExp") == true
end

-- replace() by a text: only the first time that it is there.
function replaceText(value, wanted, replacement)
    local first, last = find(value, wanted, 1, true)
    if not first then
        return value
    end
    if AVMValues.isFunction(replacement) then
        replacement = replacement(nil, wanted, first - 1, value)
    end
    return sub(value, 1, first - 1) .. text(replacement) .. sub(value, last + 1)
end

-- replace() by a RegExp: the first match, or all of them with the flag g.
function replaceMatches(value, pattern, replacement)
    local isCalled = AVMValues.isFunction(replacement)
    local parts, at = {}, 0
    while at <= #value do
        local first, last, captures = AVMRegExp.find(pattern, value, at)
        if not first then
            break
        end
        parts[#parts + 1] = sub(value, at + 1, first)
        if isCalled then
            parts[#parts + 1] = callWithMatch(replacement, value, first, last, captures)
        else
            parts[#parts + 1] = expand(text(replacement), value, first, last, captures)
        end

        -- something empty was found: the character after it stays, and the search goes on past it
        if last == first then
            parts[#parts + 1] = sub(value, last + 1, last + 1)
            at = last + 1
        else
            at = last
        end
        if not pattern.__isGlobal then
            break
        end
    end
    parts[#parts + 1] = sub(value, at + 1)
    return table.concat(parts)
end

-- fn(found, capture1, capture2..., index, value), as a text.
function callWithMatch(fn, value, first, last, captures)
    local args = { sub(value, first + 1, last) }
    for i = 1, captures.count do
        args[i + 1] = captures[i] or ""
    end
    args[captures.count + 2] = AVMString.characterIndex(value, first)
    args[captures.count + 3] = value
    return text(fn(nil, unpack(args, 1, captures.count + 3)))
end

-- The replacement text with what its $ stand for.
function expand(replacement, value, first, last, captures)
    if not find(replacement, "$", 1, true) then
        return replacement
    end
    local parts, at = {}, 1
    while true do
        local from, to, sign, digits = find(replacement, "%$([%$&`']?)(%d?%d?)", at)
        if not from then
            break
        end
        parts[#parts + 1] = sub(replacement, at, from - 1)
        parts[#parts + 1] = meaningOf(sign, digits, value, first, last, captures)
            or sub(replacement, from, to)
        at = to + 1
    end
    parts[#parts + 1] = sub(replacement, at)
    return table.concat(parts)
end

-- What $$, $&, $`, $' or $1 stands for, in a match of `value` from byte `first` to `last`; nil when
-- it means nothing. The digits after a sign are only text.
function meaningOf(sign, digits, value, first, last, captures)
    if sign == "$" then
        return "$" .. digits
    elseif sign == "&" then
        return sub(value, first + 1, last) .. digits
    elseif sign == "`" then
        return sub(value, 1, first) .. digits
    elseif sign == "'" then
        return sub(value, last + 1) .. digits
    end
    local index = tonumber(digits)
    if index and index >= 1 and index <= captures.count then
        return captures[index] or ""
    end
    return nil
end

function make(value)
    return value == nil and "" or text(value)
end

function call(_, value)
    return text(value)
end

function accepts(value)
    return type(value) == "string"
end

-- a method is found in the class and, as compiled code calls it, in the strings of Lua
for _, name in ipairs(METHOD_NAMES) do
    methods[name] = AVMString[name]
    string[name] = AVMString[name]
end

-- a string finds its methods there and not in Object, so this one it needs too
function string.hasOwnProperty(_, name)
    return name == "length"
end

AVMNatives.String = AVMNatives.define({
    name = "String",
    make = make,
    call = call,
    accepts = accepts,
    methods = methods,
    statics = statics,
})

-- the metatable of the strings of Lua gets the fields that are read in the traits of any value
local traits, meta = AVMClass.traitsOf(AVMNatives.String), getmetatable("")
meta.name = "String"
meta.class = traits.class
meta.ancestors = traits.ancestors
meta.methods = traits.methods
meta.kinds, meta.getters, meta.coerce = {}, {}, {}

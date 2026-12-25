-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Reads the pattern of a RegExp, from left to right, and makes its matcher with the pieces of
-- AVMRegExpMatchers:
--
--   alternatives   a|b      sequences between bars
--   sequence       ab       pieces one after the other
--   piece          a*       an atom and how many times it goes
--   atom           a . [a-z] \d (a) ^
--
-- Each function takes the parser, reads its part from `parser.at` on and leaves it after that.
--
-- It works on bytes, and a set of characters is a table of byte -> true. A character of more than
-- one byte counts by the first, so [é] also takes the others that start with the same byte.
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/RegExp.html
AVMRegExpParser = Object:extend()

local sub, byte = string.sub, string.byte
local Matchers = AVMRegExpMatchers

-- The characters with a meaning of their own after a \.
local ESCAPES = { n = "\n", r = "\r", t = "\t", f = "\f", v = "\v", ["0"] = "\0" }

-- How many times each mark repeats what comes before it: at least, at most.
local QUANTIFIERS = {
    ["*"] = { 0, math.huge },
    ["+"] = { 1, math.huge },
    ["?"] = { 0, 1 },
}

-- \d, \w, \s and their opposites, as sets. Filled at the end of the file.
local CLASSES = {}

local peek, take, takeIf
local parseAlternatives, parseSequence, parsePiece, parseQuantifier
local parseAtom, parseGroup, parseEscape, takeHexadecimal
local parseSet, takeSetEscape, takeRangeEnd
local setOf, addRange, addAll, negate, withBothCases

function AVMRegExpParser:new(source, flags)
    self.source = source
    self.at = 1
    self.count = 0 -- groups that capture
    self.ignoresCase = flags:find("i", 1, true) ~= nil
    self.isMultiline = flags:find("m", 1, true) ~= nil
    self.dotTakesAll = flags:find("s", 1, true) ~= nil
    self.isExtended = flags:find("x", 1, true) ~= nil
end

-- The matcher of the whole pattern, and how many groups it has.
function AVMRegExpParser:parse()
    local matcher = parseAlternatives(self)
    return matcher, self.count
end

-- The next character, "" at the end.
function peek(parser)
    return sub(parser.source, parser.at, parser.at)
end

function take(parser)
    local character = peek(parser)
    parser.at = parser.at + 1
    return character
end

-- Takes what matches a Lua pattern that starts with ^, and answers its first capture, or all of it
-- when it has none; nil when it does not match.
function takeIf(parser, pattern)
    local first, last, capture = string.find(parser.source, pattern, parser.at)
    if not first then
        return nil
    end
    parser.at = last + 1
    return capture or sub(parser.source, first, last)
end

function parseAlternatives(parser)
    local branches = { parseSequence(parser) }
    while takeIf(parser, "^|") do
        branches[#branches + 1] = parseSequence(parser)
    end
    if #branches == 1 then
        return branches[1]
    end
    return Matchers.alternatives(branches)
end

function parseSequence(parser)
    local pieces = {}
    while parser.at <= #parser.source do
        local character = peek(parser)
        if character == "|" or character == ")" then
            break
        end
        if parser.isExtended and character:find("%s") then
            parser.at = parser.at + 1 -- with the flag x, spaces are only for who reads it
        else
            pieces[#pieces + 1] = parsePiece(parser)
        end
    end
    if #pieces == 0 then
        return Matchers.empty
    end

    -- from the end, as each piece goes on with all the ones after it
    local matcher = pieces[#pieces]
    for i = #pieces - 1, 1, -1 do
        matcher = Matchers.sequence(pieces[i], matcher)
    end
    return matcher
end

function parsePiece(parser)
    local matcher, set = parseAtom(parser)
    local least, most, isLazy = parseQuantifier(parser)
    if not least then
        return matcher
    end
    if set then
        return Matchers.repeatedSet(set, least, most, isLazy)
    end
    return Matchers.repeated(matcher, least, most, isLazy)
end

-- *, +, ?, {2}, {2,} or {2,5}, with a ? after it when it takes as few as it can: at least how many
-- times, at most how many, and whether it is lazy. Nil when there is none.
function parseQuantifier(parser)
    local least, most
    local known = QUANTIFIERS[peek(parser)]
    if known then
        least, most = known[1], known[2]
        parser.at = parser.at + 1
    else
        local low, comma, high, after = string.match(parser.source, "^{(%d+)(,?)(%d*)}()",
            parser.at)
        if not low then
            return nil
        end
        least = tonumber(low)
        most = tonumber(high) or (comma == "," and math.huge or least)
        parser.at = after
    end
    local isLazy = takeIf(parser, "^%?") ~= nil
    return least, most, isLazy
end

-- The matcher of an atom and, when it is one character of a set, that set: parsePiece has a faster
-- way to repeat those.
function parseAtom(parser)
    -- the first of a character that has more than one byte, which goes whole
    local whole = takeIf(parser, "^[\192-\255][\128-\191]*")
    if whole then
        return Matchers.literal(whole)
    end

    local character = take(parser)
    if character == "(" then
        return parseGroup(parser)
    elseif character == "\\" then
        return parseEscape(parser)
    elseif character == "^" then
        return Matchers.start(parser.isMultiline)
    elseif character == "$" then
        return Matchers.stop(parser.isMultiline)
    end

    local set
    if character == "[" then
        set = parseSet(parser)
    elseif character == "." then
        set = negate(setOf(parser.dotTakesAll and "" or "\n\r"))
    else
        set = withBothCases(parser, setOf(character))
    end
    return Matchers.oneOf(set), set
end

-- What comes after a "(", with its ")":
--   (a)  (?<name>a)  (?P<name>a)   captures; the name is not kept, only its number
--   (?:a)                          only groups
--   (?=a)  (?!a)  (?<=a)  (?<!a)   looks at what comes next, or before, without taking it
function parseGroup(parser)
    local ahead = takeIf(parser, "^%?([:=!])")
    local behind = not ahead and takeIf(parser, "^%?<([=!])")

    -- groups are numbered by where they open, so before the ones inside
    local index = nil
    if not ahead and not behind then
        takeIf(parser, "^%?P?<[%a_][%w_]*>")
        parser.count = parser.count + 1
        index = parser.count
    end

    local inside = parseAlternatives(parser)
    parser.at = parser.at + 1 -- the ")"

    if index then
        return Matchers.capture(index, inside)
    elseif behind then
        return Matchers.lookBehind(inside, behind == "=")
    elseif ahead == ":" then
        return inside
    end
    return Matchers.lookAhead(inside, ahead == "=")
end

-- What comes after a \, out of a set. It answers as parseAtom does.
function parseEscape(parser)
    local character = take(parser)
    if character == "b" or character == "B" then
        return Matchers.wordBoundary(CLASSES.w, character == "b")
    end
    if CLASSES[character] then
        return Matchers.oneOf(CLASSES[character]), CLASSES[character]
    end
    if character:find("[1-9]") then
        return Matchers.backReference(tonumber(character))
    end

    character = takeHexadecimal(parser, character) or character
    if #character > 1 then
        return Matchers.literal(character)
    end
    local set = withBothCases(parser, setOf(ESCAPES[character] or character))
    return Matchers.oneOf(set), set
end

-- The character of \x41 or \u0041, after its `kind` ("x" or "u"); nil when it is not one of them.
function takeHexadecimal(parser, kind)
    local digits
    if kind == "x" then
        digits = takeIf(parser, "^%x%x")
    elseif kind == "u" then
        digits = takeIf(parser, "^%x%x%x%x")
    end
    return digits and utf8.char(tonumber(digits, 16))
end

-- The set of [a-z_] or [^a-z_], after its "[".
function parseSet(parser)
    local isNegated = takeIf(parser, "^%^") ~= nil
    local set = {}
    local previous = nil -- the byte a range can start from: the "a" when the "-" comes
    while parser.at <= #parser.source do
        local character, class = take(parser), nil
        if character == "]" then
            break
        end
        if character == "\\" then
            character, class = takeSetEscape(parser)
        end

        if class then
            addAll(set, class)
            previous = nil
        elseif character == "-" and previous and peek(parser) ~= "]" then
            addRange(set, previous, byte(takeRangeEnd(parser)))
            previous = nil
        else
            previous = byte(character)
            set[previous] = true
        end
    end

    set = withBothCases(parser, set)
    return isNegated and negate(set) or set
end

-- What comes after a \ in a set: the character, and the set it stands for when it is a \d or alike.
function takeSetEscape(parser)
    local character = take(parser)
    if CLASSES[character] then
        return character, CLASSES[character]
    end
    local hexadecimal = takeHexadecimal(parser, character)
    if hexadecimal then
        return hexadecimal
    end
    if character == "b" then
        return "\b" -- in a set it is a backspace
    end
    return ESCAPES[character] or character
end

-- The end of a range, after its "-": a character, or \u and four digits, as in [a-\u007a]. The \ of
-- any other escape is skipped, and the letter after it is the end: [\0-\n] goes up to an "n", and
-- [\0-\x1f] goes up to an "x", with "1" and "f" as two more characters. The player takes the
-- character that the escape stands for.
function takeRangeEnd(parser)
    local character = take(parser)
    if character ~= "\\" then
        return character
    end
    character = take(parser)
    return character == "u" and takeHexadecimal(parser, "u") or character
end

function setOf(characters)
    local set = {}
    for i = 1, #characters do
        set[byte(characters, i)] = true
    end
    return set
end

function addRange(set, first, last)
    for code = first, last do
        set[code] = true
    end
end

function addAll(set, other)
    for code in pairs(other) do
        set[code] = true
    end
end

function negate(set)
    local result = {}
    for code = 0, 255 do
        if not set[code] then
            result[code] = true
        end
    end
    return result
end

-- With the flag i, a letter brings its other case.
function withBothCases(parser, set)
    if not parser.ignoresCase then
        return set
    end
    local result = {}
    for code in pairs(set) do
        local character = string.char(code)
        result[code] = true
        result[byte(character:lower())] = true
        result[byte(character:upper())] = true
    end
    return result
end

CLASSES.d = setOf("0123456789")
CLASSES.s = setOf(" \t\n\r\f\v")
CLASSES.w = setOf("_0123456789")
addRange(CLASSES.w, byte("A"), byte("Z"))
addRange(CLASSES.w, byte("a"), byte("z"))
CLASSES.D, CLASSES.W, CLASSES.S = negate(CLASSES.d), negate(CLASSES.w), negate(CLASSES.s)

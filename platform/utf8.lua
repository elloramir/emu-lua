-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- UTF-8, with the functions that Lua 5.3 has for it: LuaJIT comes with none.
-- References: https://www.lua.org/manual/5.3/manual.html#6.5 and
-- https://www.rfc-editor.org/rfc/rfc3629
utf8 = {}

local byte, char, floor = string.byte, string.char, math.floor

local INVALID = "invalid UTF-8 code"

local encode, decode, isTail

-- The text of some characters, given by their numbers.
function utf8.char(...)
    local count = select("#", ...)
    if count == 1 then
        return encode((...))
    end
    local parts = {}
    for i = 1, count do
        parts[i] = encode((select(i, ...)))
    end
    return table.concat(parts)
end

-- The number of each character that starts between the bytes `from` and `to`.
function utf8.codepoint(text, from, to)
    from = from or 1
    to = to or from
    local codes, at = {}, from
    while at <= to do
        local code, size = decode(text, at)
        if not code then
            error(INVALID, 2)
        end
        codes[#codes + 1] = code
        at = at + size
    end
    return unpack(codes)
end

-- How many characters a text has. Nil, and where, when it is not UTF-8.
function utf8.len(text, from, to)
    local at, last, count = from or 1, to or -1, 0
    if last < 0 then
        last = #text + last + 1
    end
    while at <= last do
        local first = byte(text, at)
        if first < 0x80 then
            at = at + 1
        else
            local code, size = decode(text, at)
            if not code then
                return nil, at
            end
            at = at + size
        end
        count = count + 1
    end
    return count
end

-- For a loop: the place and the number of each character.
function utf8.codes(text)
    return utf8.next, text, 0
end

function utf8.next(text, at)
    at = at + 1
    while isTail(byte(text, at)) do
        at = at + 1
    end
    if at > #text then
        return nil
    end
    local code = decode(text, at)
    if not code then
        error(INVALID, 2)
    end
    return at, code
end

-- The byte where the character number `count` starts, counting from the byte `from`: forwards, or
-- backwards for a negative one, from the end when `from` is nil. 0 is the one that `from` is in.
-- Nil when there is no such character.
function utf8.offset(text, count, from)
    local at = from or (count >= 0 and 1 or #text + 1)
    if count == 0 then
        while at > 1 and isTail(byte(text, at)) do
            at = at - 1
        end
        return at
    end
    if isTail(byte(text, at)) then
        error("initial position is a continuation byte", 2)
    end

    -- one character at a time: backwards it is there when `count` gets to 0, and forwards to 1
    while count < 0 and at > 1 do
        repeat
            at = at - 1
        until at <= 1 or not isTail(byte(text, at))
        count = count + 1
    end
    while count > 1 and at <= #text do
        repeat
            at = at + 1
        until not isTail(byte(text, at))
        count = count - 1
    end
    if count == 0 or count == 1 then
        return at
    end
    return nil
end

function encode(code)
    if code < 0x80 then
        return char(code)
    elseif code < 0x800 then
        return char(0xC0 + floor(code / 64), 0x80 + code % 64)
    elseif code < 0x10000 then
        return char(0xE0 + floor(code / 4096), 0x80 + floor(code / 64) % 64, 0x80 + code % 64)
    end
    return char(0xF0 + floor(code / 262144), 0x80 + floor(code / 4096) % 64,
        0x80 + floor(code / 64) % 64, 0x80 + code % 64)
end

-- The character at a byte, and how many bytes it is. Nil when there is none there, or when it is
-- written with more bytes than it needs.
function decode(text, at)
    local first = byte(text, at)
    if not first then
        return nil
    elseif first < 0x80 then
        return first, 1
    elseif first < 0xC0 or first >= 0xF8 then
        return nil
    end

    -- how many bytes it is, and the first number that needs so many
    local size, least = 4, 0x10000
    if first < 0xE0 then
        size, least = 2, 0x80
    elseif first < 0xF0 then
        size, least = 3, 0x800
    end

    local code = first % 2 ^ (7 - size) -- the bits of the first byte after its mark
    for i = 1, size - 1 do
        local tail = byte(text, at + i)
        if not isTail(tail) then
            return nil
        end
        code = code * 64 + tail % 64
    end

    local isSurrogate = code >= 0xD800 and code <= 0xDFFF
    if code < least or code > 0x10FFFF or isSurrogate then
        return nil
    end
    return code, size
end

function isTail(value)
    return value ~= nil and value >= 0x80 and value < 0xC0
end

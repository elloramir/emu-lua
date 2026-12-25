-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Pieces of Lua source: constants, names and lists, as the files of avm/emit/ write them. Nothing
-- here knows the AVM2: text goes in and text comes out.
AVMCode = {}

local KEYWORDS = {}
for word in ([[and break do else elseif end false for function goto if in local nil not or repeat
    return then true until while]]):gmatch("%a+") do
    KEYWORDS[word] = true
end

-- A string constant. %q writes a line break as a backslash and a line break, which is right, but
-- costs a line.
function AVMCode.quote(text)
    return (("%q"):format(text):gsub("\\\n", "\\n"):gsub("\r", "\\r"))
end

-- Any constant. NAN, HUGE and NULL are names every chunk declares (see avm/compiler.lua).
function AVMCode.literal(value)
    if type(value) == "string" then
        return AVMCode.quote(value)
    end
    if value == Abc.NULL then
        return "NULL"
    end
    if type(value) ~= "number" then
        return tostring(value)
    end

    if value ~= value then
        return "NAN"
    end
    if value == math.huge then
        return "HUGE"
    end
    if value == -math.huge then
        return "(-HUGE)"
    end
    -- 17 digits give back the same double; a negative one can come after a minus: a - (-1)
    local text = ("%.17g"):format(value)
    return value < 0 and "(" .. text .. ")" or text
end

-- Whether Lua takes `name` after a dot: "x" does, "end" and "my-name" do not.
function AVMCode.isField(name)
    return name:match("^[%a_][%w_]*$") ~= nil and not KEYWORDS[name]
end

-- The property `name` of `object`, which is code that a dot can follow (see AVMCode.receiver).
function AVMCode.member(object, name)
    if AVMCode.isField(name) then
        return object .. "." .. name
    end
    return object .. "[" .. AVMCode.quote(name) .. "]"
end

-- A value as something a dot can follow: constants and operations need parentheses.
function AVMCode.receiver(value)
    local isPath = value:match("^[%a_][%w_%.%[%]]*$")
    if isPath and value ~= "nil" and value ~= "true" and value ~= "false" then
        return value
    end
    return "(" .. value .. ")"
end

-- "first, rest", where `rest` is a list that can be empty: the arguments of a call after `this`.
function AVMCode.list(first, rest)
    if rest == "" then
        return first
    end
    return first .. ", " .. rest
end

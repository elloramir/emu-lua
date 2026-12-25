-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The functions and constants of ActionScript that are in no package: trace, parseInt, isNaN,
-- escape...
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/package.html
local GLOBAL = AVMNatives.package("")

local number, int, text = AVMValues.number, AVMValues.int, AVMValues.text
local huge = math.huge

local NAN = 0 / 0

-- The characters that each function escapes: all but the ones listed.
local ESCAPED = {
    escape             = "[^%w@%-_%.%*%+/]",
    encodeURI          = "[^%w;/%?:@&=%+%$,#%-_%.!~%*'%(%)]",
    encodeURIComponent = "[^%w%-_%.!~%*'%(%)]",
}

-- What parseFloat takes from the start of a text, the longest first.
local NUMBER_FORMS = {
    "^[+-]?%d+%.?%d*[eE][+-]?%d+", -- 12.5e3
    "^[+-]?%.%d+[eE][+-]?%d+",     -- .5e3
    "^[+-]?%d+%.?%d*",             -- 12.5
    "^[+-]?%.%d+",                 -- .5
}

local escaped, percent, unescapeByte

GLOBAL.NaN = NAN
GLOBAL.Infinity = huge

-- Prints only when the variable EMU_TRACE is set: games leave a lot of these in.
function GLOBAL.trace(_, ...)
    if not os.getenv("EMU_TRACE") then
        return
    end
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = text((select(i, ...)))
    end
    print("trace: " .. table.concat(parts, " "))
end

function GLOBAL.isNaN(_, value)
    local n = number(value)
    return n ~= n
end

function GLOBAL.isFinite(_, value)
    return AVMValues.isFinite(number(value))
end

function GLOBAL.isXMLName(_, value)
    return type(value) == "string" and value:find("^[%a_][%w_%-%.]*$") ~= nil
end

function GLOBAL.parseInt(_, value, radix)
    local source = text(value):gsub("^%s+", "")
    local sign, rest = source:match("^([+-]?)(.*)$")

    -- without a radix, "0x" says it is 16
    radix = radix and int(radix) or 0
    if (radix == 0 or radix == 16) and rest:find("^0[xX]") then
        rest = rest:sub(3)
        radix = 16
    end
    if radix == 0 then
        radix = 10
    end

    -- the digits there are, up to the first thing that is not one
    local result, count = 0, 0
    for i = 1, #rest do
        local digit = tonumber(rest:sub(i, i), 36)
        if not digit or digit >= radix then
            break
        end
        result = result * radix + digit
        count = count + 1
    end
    if count == 0 then
        return NAN
    end
    return sign == "-" and -result or result
end

function GLOBAL.parseFloat(_, value)
    local source = text(value):match("^%s*(.*)$")
    for _, form in ipairs(NUMBER_FORMS) do
        local digits = source:match(form)
        if digits then
            return tonumber(digits)
        end
    end
    local sign = source:match("^([+-]?)Infinity")
    if sign then
        return sign == "-" and -huge or huge
    end
    return NAN
end

function GLOBAL.escape(_, value)
    return escaped(value, ESCAPED.escape)
end

function GLOBAL.encodeURI(_, value)
    return escaped(value, ESCAPED.encodeURI)
end

function GLOBAL.encodeURIComponent(_, value)
    return escaped(value, ESCAPED.encodeURIComponent)
end

function GLOBAL.unescape(_, value)
    return (text(value):gsub("%%(%x%x)", unescapeByte))
end

GLOBAL.decodeURI = GLOBAL.unescape
GLOBAL.decodeURIComponent = GLOBAL.unescape

-- Goes byte by byte: "é" is two of them in UTF-8, "%C3%A9".
function escaped(value, pattern)
    return (text(value):gsub(pattern, percent))
end

function percent(character)
    return ("%%%02X"):format(character:byte())
end

function unescapeByte(digits)
    return string.char(tonumber(digits, 16))
end

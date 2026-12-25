-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The values of ActionScript as Lua holds them, and how they convert, compare and print:
--   undefined               nil
--   null                    AVMValues.NULL, a table that throws when it is used as an object
--   Boolean, Number, String Lua booleans, numbers and strings (int, uint: numbers kept in range)
--   any object              a table whose metatable is the traits of its class (avm/class.lua)
--
-- The properties of an object are fields of its table, under their own names: compiled code reads
-- `o.name` and calls `o:name(...)`, and the metatable answers for getters and methods. A method is
-- a plain Lua function(this, ...), so one is never a value of a script: reading it gives a Function
-- object bound to its object (AVMRuntime.bind).
--
-- Strings are UTF-8. Positions in them count characters: AVMString deals with the difference.
--
-- The conversions and the operators follow ECMAScript, sections 9 and 11 of
-- https://262.ecma-international.org/5.1/
AVMValues = {}

local floor, ceil = math.floor, math.ceil
local huge = math.huge
local match, format = string.match, string.format

local NULL = Abc.NULL

local NAN = 0 / 0
local UINT_RANGE = 2 ^ 32
local INT_LIMIT = 2 ^ 31

-- from here up a number prints with an exponent
local MAX_PLAIN = 1e21

-- integers under this keep their text
local MAX_KEPT_INTEGER = 100000

AVMValues.NULL = NULL

-- What the name of a field starts with when the player keeps it in an object of a script, like
-- `__time` in a Date: loops and the like leave these out.
AVMValues.HIDDEN_PREFIX = "__"

local integers = {} -- number -> its text: small ones are used as keys over and over

local toPrimitive, numberToText, parseNumber, wrap, throwNull

-- Boolean(value): undefined, null, false, 0, NaN and "" are false.
function AVMValues.truthy(value)
    if not value or value == NULL or value == 0 or value == "" then
        return false
    end
    return value == value -- NaN is false
end

-- Number(value). Undefined is NaN, and null is 0.
function AVMValues.number(value)
    local kind = type(value)
    if kind == "number" then
        return value
    end
    if kind == "string" then
        return parseNumber(value)
    end
    if value == true then
        return 1
    end
    if value == false or value == NULL then
        return 0
    end
    if value == nil then
        return NAN
    end
    return AVMValues.number(toPrimitive(value, "number"))
end

-- String(value).
function AVMValues.text(value)
    local kind = type(value)
    if kind == "string" then
        return value
    end
    if kind == "number" then
        return integers[value] or numberToText(value)
    end
    if value == nil then
        return "undefined"
    end
    if value == NULL then
        return "null"
    end
    if kind == "boolean" then
        return value and "true" or "false"
    end
    return AVMValues.text(toPrimitive(value, "string"))
end

-- What a variable of type String takes: null stays null, and undefined becomes it.
function AVMValues.coerceText(value)
    if type(value) == "string" or value == NULL then
        return value
    end
    if value == nil then
        return NULL
    end
    return AVMValues.text(value)
end

-- What a variable of the type of a class takes. The class itself is not checked.
function AVMValues.coerceObject(value)
    if value == nil then
        return NULL
    end
    return value
end

-- ==, as ActionScript has it (null and undefined are alike, numbers and strings compare as
-- numbers).
function AVMValues.equals(a, b)
    if a == b then
        return true
    end
    local kindA, kindB = type(a), type(b)
    if a == nil or a == NULL then
        return b == nil or b == NULL
    end
    if b == nil or b == NULL then
        return false
    end

    if kindA == kindB then
        if kindA == "table" then
            return AVMValues.isXML(a) and AVMValues.isXML(b)
                and AVMValues.text(a) == AVMValues.text(b)
        end
        return false
    end
    if kindA == "table" then
        return AVMValues.equals(toPrimitive(a, "number"), b)
    end
    if kindB == "table" then
        return AVMValues.equals(a, toPrimitive(b, "number"))
    end
    return AVMValues.number(a) == AVMValues.number(b)
end

-- <, <=, >, >= take two strings as strings and anything else as numbers: the two operands as they
-- are compared.
function AVMValues.ordered(a, b)
    if type(a) == "table" and a ~= NULL then
        a = toPrimitive(a, "number")
    end
    if type(b) == "table" and b ~= NULL then
        b = toPrimitive(b, "number")
    end
    if type(a) == "string" and type(b) == "string" then
        return a, b
    end
    return AVMValues.number(a), AVMValues.number(b)
end

-- +: numbers add, and anything with a string or an object in it joins as text.
function AVMValues.add(a, b)
    local kindA, kindB = type(a), type(b)
    if kindA == "number" and kindB == "number" then
        return a + b
    end
    if kindA == "string" and kindB == "string" then
        return a .. b
    end

    if AVMValues.isXML(a) and AVMValues.isXML(b) then
        return AVMXML.join(a, b)
    end
    if kindA == "table" and a ~= NULL then
        a = toPrimitive(a)
        kindA = type(a)
    end
    if kindB == "table" and b ~= NULL then
        b = toPrimitive(b)
        kindB = type(b)
    end
    if kindA == "string" or kindB == "string" then
        return AVMValues.text(a) .. AVMValues.text(b)
    end
    return AVMValues.number(a) + AVMValues.number(b)
end

-- %: the result has the sign of `a`, which is what fmod does and the % of Lua does not.
function AVMValues.modulo(a, b)
    a, b = AVMValues.number(a), AVMValues.number(b)
    if b == 0 or a ~= a or b ~= b or a == huge or a == -huge then
        return NAN
    end
    if b == huge or b == -huge then
        return a
    end
    return math.fmod(a, b)
end

-- A number as a 32-bit integer (int), cut and not rounded, 0 for what is not finite.
function AVMValues.int(value)
    if type(value) ~= "number" then
        value = AVMValues.number(value)
    end
    if value >= 0 and value < INT_LIMIT then
        return floor(value)
    end
    if value < 0 and value >= -INT_LIMIT then
        return ceil(value) + 0 -- no -0
    end
    local n = wrap(value)
    if n >= INT_LIMIT then
        n = n - UINT_RANGE
    end
    return n
end

-- The same as an unsigned one (uint).
function AVMValues.uint(value)
    if type(value) ~= "number" then
        value = AVMValues.number(value)
    end
    if value >= 0 and value < UINT_RANGE then
        return floor(value)
    end
    return wrap(value)
end

-- typeof. The type of null is "object", as in JavaScript.
function AVMValues.typeName(value)
    local kind = type(value)
    if kind == "number" or kind == "string" or kind == "boolean" then
        return kind
    end
    if value == nil then
        return "undefined"
    end
    if AVMValues.isFunction(value) then
        return "function"
    end
    if AVMValues.isXML(value) then
        return "xml"
    end
    return "object"
end

-- Whether `value` is a Function object. A Lua function is never a value of a script.
function AVMValues.isFunction(value)
    if type(value) ~= "table" then
        return false
    end
    local traits = getmetatable(value)
    return traits ~= nil and traits.isFunction == true
end

-- Whether a number is neither NaN nor an infinity.
function AVMValues.isFinite(number)
    return number == number and number ~= huge and number ~= -huge
end

function AVMValues.isXML(value)
    if type(value) ~= "table" then
        return false
    end
    local traits = getmetatable(value)
    return traits ~= nil and traits.isXML == true
end

-- Whether `value` can hold properties.
function AVMValues.isObject(value)
    return type(value) == "table" and value ~= NULL
end

-- An object as a string, a number or a boolean: what its valueOf or its toString gives.
function toPrimitive(value, hint)
    if not hint then
        hint = getmetatable(value).isDate and "string" or "number"
    end
    local first, second = "valueOf", "toString"
    if hint == "string" then
        first, second = second, first
    end

    for _, name in ipairs({ first, second }) do
        local method = value[name]
        if method then
            local result = method(value)
            if type(result) ~= "table" or result == NULL then
                return result
            end
        end
    end
    return "[object Object]"
end

-- 1234.5 as "1234.5", 1e21 as "1e+21".
function numberToText(n)
    if n ~= n then
        return "NaN"
    end
    if n == huge then
        return "Infinity"
    end
    if n == -huge then
        return "-Infinity"
    end

    if n == floor(n) and n < MAX_PLAIN and n > -MAX_PLAIN then
        local text = format("%.0f", n)
        if n == 0 then
            text = "0"
        end
        if n < MAX_KEPT_INTEGER and n > -MAX_KEPT_INTEGER then
            integers[n] = text
        end
        return text
    end

    -- the shortest digits that give the same number back
    local text = format("%.15g", n)
    if tonumber(text) ~= n then
        text = format("%.16g", n)
    end
    if tonumber(text) ~= n then
        text = format("%.17g", n)
    end

    -- C starts using exponents sooner (0.00001) and writes them with two digits
    local mantissa, sign, exponent = match(text, "^(.-)e([+-])0*(%d+)$")
    if not mantissa then
        return text
    end
    if sign == "-" and tonumber(exponent) < 7 then
        return (format("%.20f", n):gsub("0+$", ""))
    end
    return mantissa .. "e" .. sign .. exponent
end

-- The number a whole text is, NaN when it is not one. An empty text is 0.
function parseNumber(text)
    local number = tonumber(text)
    if number then
        -- Lua also takes "nan", "inf" and "0x1p4"
        if match(text, "[%a]") and not match(text, "^%s*[%d%.+-]+[eE]?[+-]?%d*%s*$")
            and not match(text, "^%s*0[xX]%x+%s*$") then
            return NAN
        end
        return number
    end

    if not match(text, "%S") then
        return 0
    end
    local sign = match(text, "^%s*([+-]?)Infinity%s*$")
    if sign then
        return sign == "-" and -huge or huge
    end
    return NAN
end

-- Any number in the range of uint, as the machine wraps it.
function wrap(value)
    if not AVMValues.isFinite(value) then
        return 0
    end
    if value < 0 then
        value = ceil(value)
    else
        value = floor(value)
    end
    return value % UINT_RANGE
end

function throwNull(_, name)
    AVMRuntime.throwNull(name)
end

-- Using null as an object is an error of the script, that it can catch.
setmetatable(NULL, { __index = throwNull, __newindex = throwNull })

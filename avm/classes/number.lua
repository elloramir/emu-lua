-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Number, int and uint of ActionScript. All three are Lua numbers, so they share their methods, and
-- the class of a value depends only on the value: 3 is a Number, an int and a uint.
-- References: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Number.html,
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/int.html
-- and https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/uint.html
local number, int, uint, text = AVMValues.number, AVMValues.int, AVMValues.uint, AVMValues.text
local floor, huge = math.floor, math.huge

local INT_MIN, INT_MAX = -2147483648, 2147483647
local UINT_MAX = 4294967295

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

local NUMBER_CONSTANTS = {
    NaN               = 0 / 0,
    MAX_VALUE         = 1.7976931348623157e308,
    MIN_VALUE         = 4.9406564584124654e-324,
    POSITIVE_INFINITY = huge,
    NEGATIVE_INFINITY = -huge,
}

local methods = {}

local makeNumber, callNumber, isNumber, callInt, isInt, callUint, isUint
local fixed, radixText

function methods.toString(this, radix)
    radix = radix and int(radix) or 10
    if radix == 10 then
        return text(this)
    end
    return radixText(this, radix)
end

function methods.toFixed(this, digits)
    return fixed(this, digits and int(digits) or 0)
end

function methods.toPrecision(this, digits)
    if digits == nil then
        return text(this)
    end
    return ("%." .. int(digits) .. "g"):format(this)
end

function methods.toExponential(this, digits)
    digits = digits and int(digits) or 6
    local result = ("%." .. digits .. "e"):format(this)
    -- C writes at least two digits in the exponent: 1e+05
    return (result:gsub("e([+-])0+(%d)", "e%1%2"))
end

function methods.valueOf(this)
    return this
end

-- Halves go away from zero, unlike in C.
function fixed(n, digits)
    if not AVMValues.isFinite(n) then
        return text(n)
    end
    local scale = 10 ^ digits
    local rounded = floor(math.abs(n) * scale + 0.5) / scale
    if n < 0 and rounded ~= 0 then -- no "-0"
        rounded = -rounded
    end
    return ("%." .. digits .. "f"):format(rounded)
end

-- The number in another base, 2 to 36. What is after the point is left out.
function radixText(n, radix)
    if not AVMValues.isFinite(n) then
        return text(n)
    end
    local digits, whole = "", floor(math.abs(n))
    repeat
        local digit = whole % radix
        digits = DIGITS:sub(digit + 1, digit + 1) .. digits
        whole = floor(whole / radix)
    until whole == 0
    return (n < 0 and "-" or "") .. digits
end

-- Number() is 0, though Number(undefined) should be NaN: both come here as nil.
function makeNumber(value)
    if value == nil then
        return 0
    end
    return number(value)
end

function callNumber(_, value)
    return makeNumber(value)
end

function isNumber(value)
    return type(value) == "number"
end

function callInt(_, value)
    return int(value or 0)
end

function isInt(value)
    return type(value) == "number" and value == floor(value)
        and value >= INT_MIN and value <= INT_MAX
end

function callUint(_, value)
    return uint(value or 0)
end

function isUint(value)
    return type(value) == "number" and value == floor(value) and value >= 0 and value <= UINT_MAX
end

AVMNatives.Number = AVMNatives.define({
    name = "Number",
    make = makeNumber,
    call = callNumber,
    accepts = isNumber,
    methods = methods,
    statics = NUMBER_CONSTANTS,
})

AVMNatives.int = AVMNatives.define({
    name = "int",
    make = int,
    call = callInt,
    accepts = isInt,
    methods = methods,
    statics = { MIN_VALUE = INT_MIN, MAX_VALUE = INT_MAX },
})

AVMNatives.define({
    name = "uint",
    make = uint,
    call = callUint,
    accepts = isUint,
    methods = methods,
    statics = { MIN_VALUE = 0, MAX_VALUE = UINT_MAX },
})

-- Lua numbers answer to these methods: the compiled code writes n:toFixed(2).
debug.setmetatable(0, AVMClass.traitsOf(AVMNatives.Number))

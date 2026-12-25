-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Math of ActionScript: the `math` of Lua, with the arguments converted to numbers.
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Math.html
local number = AVMValues.number
local floor, huge = math.floor, math.huge

local NAN = 0 / 0

local statics = {
    PI      = math.pi,
    E       = math.exp(1),
    LN2     = math.log(2),
    LN10    = math.log(10),
    LOG2E   = 1 / math.log(2),
    LOG10E  = 1 / math.log(10),
    SQRT2   = math.sqrt(2),
    SQRT1_2 = math.sqrt(0.5),
}

function statics.abs(_, n)
    return math.abs(number(n))
end

function statics.floor(_, n)
    return floor(number(n))
end

function statics.ceil(_, n)
    return math.ceil(number(n))
end

-- Halves go up, also the negative ones: -2.5 is -2.
function statics.round(_, n)
    return floor(number(n) + 0.5)
end

function statics.sqrt(_, n)
    return math.sqrt(number(n))
end

function statics.sin(_, n)
    return math.sin(number(n))
end

function statics.cos(_, n)
    return math.cos(number(n))
end

function statics.tan(_, n)
    return math.tan(number(n))
end

function statics.asin(_, n)
    return math.asin(number(n))
end

function statics.acos(_, n)
    return math.acos(number(n))
end

function statics.atan(_, n)
    return math.atan(number(n))
end

function statics.atan2(_, y, x)
    return math.atan2(number(y), number(x))
end

function statics.exp(_, n)
    return math.exp(number(n))
end

function statics.log(_, n)
    return math.log(number(n))
end

function statics.pow(_, base, exponent)
    return number(base) ^ number(exponent)
end

function statics.random()
    return math.random()
end

-- One NaN makes the answer NaN, which math.max does not do. -Infinity with no arguments.
function statics.max(_, ...)
    local most = -huge
    for i = 1, select("#", ...) do
        local n = number((select(i, ...)))
        if n ~= n then
            return NAN
        end
        if n > most then
            most = n
        end
    end
    return most
end

function statics.min(_, ...)
    local least = huge
    for i = 1, select("#", ...) do
        local n = number((select(i, ...)))
        if n ~= n then
            return NAN
        end
        if n < least then
            least = n
        end
    end
    return least
end

AVMNatives.define({
    name = "Math",
    statics = statics,
})

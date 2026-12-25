-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Arithmetic, bits, comparisons and logic. Opcodes that only differ in an expression share a
-- function, and the expressions are in the tables below: { template, kind of the result }.
local emit = AVMEmitter.opcodes

-- One number. Those with an int as the result convert it to one first.
local UNARY = {
    negate      = { "(-%s)", "num" },
    increment   = { "(%s + 1)", "num" },
    decrement   = { "(%s - 1)", "num" },
    negate_i    = { "(-%s)", "int" },
    increment_i = { "(%s + 1)", "int" },
    decrement_i = { "(%s - 1)", "int" },
}

-- Two numbers.
local ARITHMETIC = {
    subtract   = { "(%s - %s)", "num" },
    multiply   = { "(%s * %s)", "num" },
    divide     = { "(%s / %s)", "num" },
    add_i      = { "tobit(%s + %s)", "int" },
    subtract_i = { "tobit(%s - %s)", "int" },
    multiply_i = { "multiplyInts(%s, %s)", "int" },
}
local ARITHMETIC_HELPERS = { "tobit", "multiplyInts" }

-- Two 32-bit integers. LuaJIT counts only the low 5 bits of the distance of a shift, as the AVM2
-- does. Its results have a sign, which urshift has to take off.
local BITWISE = {
    lshift  = { "lshift(%s, %s)", "int" },
    rshift  = { "arshift(%s, %s)", "int" },
    urshift = { "(rshift(%s, %s) %% 4294967296)", "num" },
    bitand  = { "band(%s, %s)", "int" },
    bitor   = { "bor(%s, %s)", "int" },
    bitxor  = { "bxor(%s, %s)", "int" },
}
local BITWISE_HELPERS = { "lshift", "rshift", "arshift", "band", "bor", "bxor" }

local COMPARISONS = {
    lessthan      = "(%s < %s)",
    lessequals    = "(%s <= %s)",
    greaterthan   = "(%s > %s)",
    greaterequals = "(%s >= %s)",
}

local emitUnary, emitArithmetic, emitBitwise, emitComparison, pushBinary

function emit.add(writer)
    local b, kindB, infoB = writer:pop()
    local a, kindA, infoA = writer:pop()
    if AVMTypes.isNumber(kindA) and AVMTypes.isNumber(kindB) then
        writer:pushResult(("(%s + %s)"):format(a, b), "num", true, infoA, infoB)
        return
    end

    -- a text with anything is a text
    if kindA == "str" or kindB == "str" then
        a, b = AVMTypes.textOf(writer, a, kindA), AVMTypes.textOf(writer, b, kindB)
        local isPure = AVMTypes.isPrimitive(kindA) and AVMTypes.isPrimitive(kindB)
        writer:pushResult(("(%s .. %s)"):format(a, b), "str", isPure, infoA, infoB)
        return
    end
    writer:push(("%s(%s, %s)"):format(writer:use("add"), a, b), "object")
end

function emit.modulo(writer)
    local b = writer:pop()
    local a = writer:pop()
    writer:push(("%s(%s, %s)"):format(writer:use("modulo"), a, b), "num")
end

function emit.bitnot(writer)
    local value, kind, info = writer:pop()
    local source = writer:use("bnot") .. "(" .. AVMTypes.intOf(writer, value, kind) .. ")"
    writer:pushResult(source, "int", AVMTypes.isPrimitive(kind), info)
end

emit["not"] = function(writer)
    local value, kind, info = writer:popAtom()
    local source = "not " .. AVMTypes.conditionOf(writer, value, kind, info.isAtom)
    writer:pushResult(source, "bool", true, info)
end

function emit.equals(writer)
    local b, kindB, infoB = writer:popAtom()
    local a, kindA, infoA = writer:popAtom()
    local source = AVMTypes.equality(writer, a, kindA, b, kindB)
    local isPure = AVMTypes.isPrimitive(kindA) and AVMTypes.isPrimitive(kindB)
    writer:pushResult(source, "bool", isPure, infoA, infoB)
end

function emit.strictequals(writer)
    local b, _, infoB = writer:pop()
    local a, _, infoA = writer:pop()
    writer:pushResult(("(%s == %s)"):format(a, b), "bool", true, infoA, infoB)
end

function emitUnary(writer, ins)
    local operation = UNARY[ins.name]
    local value, kind, info = writer:pop()
    if operation[2] == "int" then
        value = AVMTypes.intOf(writer, value, kind)
    else
        value = AVMTypes.numberOf(writer, value, kind)
    end
    writer:pushResult(operation[1]:format(value), operation[2], AVMTypes.isPrimitive(kind), info)
end

function emitArithmetic(writer, ins)
    pushBinary(writer, ARITHMETIC[ins.name], AVMTypes.numberOf, ARITHMETIC_HELPERS)
end

function emitBitwise(writer, ins)
    pushBinary(writer, BITWISE[ins.name], AVMTypes.intOf, BITWISE_HELPERS)
end

function emitComparison(writer, ins)
    local a, b, infoA, infoB = AVMTypes.popOrdered(writer)
    local isPure = a ~= "x" -- a scratch local does not last
    writer:pushResult(COMPARISONS[ins.name]:format(a, b), "bool", isPure, infoA, infoB)
end

-- An operation over two values that `convert` makes numbers of. It declares all the helpers of its
-- table, whichever it uses.
function pushBinary(writer, operation, convert, helpers)
    local b, kindB, infoB = writer:pop()
    local a, kindA, infoA = writer:pop()
    a, b = convert(writer, a, kindA), convert(writer, b, kindB)
    for _, name in ipairs(helpers) do
        writer:use(name)
    end
    local isPure = AVMTypes.isPrimitive(kindA) and AVMTypes.isPrimitive(kindB)
    writer:pushResult(operation[1]:format(a, b), operation[2], isPure, infoA, infoB)
end

for name in pairs(UNARY) do
    emit[name] = emitUnary
end
for name in pairs(ARITHMETIC) do
    emit[name] = emitArithmetic
end
for name in pairs(BITWISE) do
    emit[name] = emitBitwise
end
for name in pairs(COMPARISONS) do
    emit[name] = emitComparison
end

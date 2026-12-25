-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Control flow: branches, returns and throw. L<n> is the label of instruction n; avm/compiler.lua
-- puts them. Before any jump the stack settles, as the code it goes to reads the slots.
local emit = AVMEmitter.opcodes

-- With a NaN every comparison is false, so ifnlt (not less than) is not the same as ifge.
local ORDER_BRANCHES = {
    iflt  = "%s < %s",
    ifle  = "%s <= %s",
    ifgt  = "%s > %s",
    ifge  = "%s >= %s",
    ifnlt = "not (%s < %s)",
    ifnle = "not (%s <= %s)",
    ifngt = "not (%s > %s)",
    ifnge = "not (%s >= %s)",
}

local EQUALITY_BRANCHES = {
    ifeq       = { isStrict = false, isNegated = false },
    ifne       = { isStrict = false, isNegated = true },
    ifstricteq = { isStrict = true,  isNegated = false },
    ifstrictne = { isStrict = true,  isNegated = true },
}

local emitOrderBranch, emitEqualityBranch, jumpIf

function emit.jump(writer, ins)
    writer:settle()
    writer:line("goto L%d", ins.a)
end

function emit.iftrue(writer, ins)
    local value, kind, info = writer:popAtom()
    jumpIf(writer, AVMTypes.conditionOf(writer, value, kind, info.isAtom), ins.a)
end

function emit.iffalse(writer, ins)
    local value, kind, info = writer:popAtom()
    jumpIf(writer, "not " .. AVMTypes.conditionOf(writer, value, kind, info.isAtom), ins.a)
end

-- Case 0 is the first of `ins.b`; anything that is not the number of a case goes to the default,
-- `ins.a`.
function emit.lookupswitch(writer, ins)
    local value, kind = writer:pop()
    writer:line("x = %s", AVMTypes.intOf(writer, value, kind))
    writer:settle()
    for case, target in ipairs(ins.b) do
        writer:line("if x == %d then goto L%d end", case - 1, target)
    end
    writer:line("goto L%d", ins.a)
end

-- Lua only takes a return at the end of a block, hence the do..end.
function emit.returnvoid(writer)
    writer:line("do return end")
end

function emit.returnvalue(writer, _, unit)
    local value, kind, info = writer:popAtom()
    value = AVMTypes.coerce(writer, value, kind, info.isAtom, unit.method.returns)
    writer:line("do return %s end", value)
end

function emit.throw(writer)
    local value = writer:pop()
    writer:line("%s(%s)", writer:use("throwValue"), value)
end

function emitOrderBranch(writer, ins)
    local a, b = AVMTypes.popOrdered(writer)
    jumpIf(writer, ORDER_BRANCHES[ins.name]:format(a, b), ins.a)
end

function emitEqualityBranch(writer, ins)
    local branch = EQUALITY_BRANCHES[ins.name]
    local b, kindB = writer:popAtom()
    local a, kindA = writer:popAtom()

    local condition
    if branch.isStrict then
        condition = ("(%s == %s)"):format(a, b)
    else
        condition = AVMTypes.equality(writer, a, kindA, b, kindB)
    end
    if branch.isNegated then
        condition = "not " .. condition
    end
    jumpIf(writer, condition, ins.a)
end

function jumpIf(writer, condition, target)
    writer:settle()
    writer:line("if %s then goto L%d end", condition, target)
end

for name in pairs(ORDER_BRANCHES) do
    emit[name] = emitOrderBranch
end
for name in pairs(EQUALITY_BRANCHES) do
    emit[name] = emitEqualityBranch
end

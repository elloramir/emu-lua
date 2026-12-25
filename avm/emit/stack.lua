-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Constants, the operand stack itself, and the registers.
local emit = AVMEmitter.opcodes

-- What some opcodes push, whatever their operands: { expression, kind }.
local PUSHED_VALUES = {
    pushnull      = { "NULL", "null" },
    pushundefined = { "nil", "undefined" },
    pushtrue      = { "true", "bool" },
    pushfalse     = { "false", "bool" },
    pushnan       = { "NAN", "num" },
    -- names have no namespaces here: what takes this one from the stack drops it
    pushnamespace = { "nil", "undefined" },
}

local PURE_ATOM = { isPure = true, isAtom = true }

local emitPushedValue, pushConstant, signed, step, stepInt

-- Constants.

-- The operand of pushbyte and pushshort is read unsigned, but it has a sign.
function emit.pushbyte(writer, ins)
    pushConstant(writer, signed(ins.a, 8), "int")
end

function emit.pushshort(writer, ins)
    pushConstant(writer, signed(ins.a, 16), "int")
end

function emit.pushstring(writer, ins, unit)
    pushConstant(writer, unit.data.pool.strings[ins.a] or "", "str")
end

function emit.pushint(writer, ins, unit)
    pushConstant(writer, unit.data.pool.ints[ins.a] or 0, "int")
end

function emit.pushuint(writer, ins, unit)
    pushConstant(writer, unit.data.pool.uints[ins.a] or 0, "num")
end

function emit.pushdouble(writer, ins, unit)
    pushConstant(writer, unit.data.pool.doubles[ins.a] or 0 / 0, "num")
end

-- The stack.

function emit.pop(writer)
    writer:pop()
end

function emit.dup(writer)
    local value, info, reads = writer:top()
    writer:push(value, info.kind, {
        isPure = true, isAtom = true, registers = info.registers, reads = reads,
        note = info.note,
    })
end

function emit.swap(writer)
    writer:settle()
    local n = writer.height
    local top, under = writer:slot(n), writer:slot(n - 1)
    writer:line("%s, %s = %s, %s", top, under, under, top)
    writer.slots[n], writer.slots[n - 1] = writer.slots[n - 1], writer.slots[n]
end

-- The registers.

function emit.getlocal(writer, ins, unit)
    local note = ins.a == 0 and unit.thisNote or writer:registerNote(ins.a)
    writer:push(writer:register(ins.a), writer:registerKind(ins.a), {
        isPure = true, isAtom = true, registers = { [ins.a] = true }, note = note,
    })
end

function emit.setlocal(writer, ins)
    local value, kind, info = writer:pop()
    writer:setRegister(ins.a, value, kind)
    writer:setRegisterNote(ins.a, info.note)
end

function emit.kill(writer, ins)
    writer:clearRegister(ins.a)
end

function emit.inclocal(writer, ins)
    step(writer, ins.a, " + 1")
end

function emit.declocal(writer, ins)
    step(writer, ins.a, " - 1")
end

function emit.inclocal_i(writer, ins)
    stepInt(writer, ins.a, " + 1")
end

function emit.declocal_i(writer, ins)
    stepInt(writer, ins.a, " - 1")
end

function emitPushedValue(writer, ins)
    local value = PUSHED_VALUES[ins.name]
    writer:push(value[1], value[2], PURE_ATOM)
end

function pushConstant(writer, value, kind)
    writer:push(AVMCode.literal(value), kind, PURE_ATOM)
end

-- The low `bits` bits of `value` as a signed integer.
function signed(value, bits)
    local range = 2 ^ bits
    local low = value % range
    if low >= range / 2 then
        return low - range
    end
    return low
end

-- Adds to register `n`, as a Number. One that holds an int is still taken as an int.
function step(writer, n, change)
    local register, kind = writer:register(n), writer:registerKind(n)
    local newKind = kind == "int" and "int" or "num"
    writer:setRegister(n, AVMTypes.numberOf(writer, register, kind) .. change, newKind)
end

function stepInt(writer, n, change)
    local register, kind = writer:register(n), writer:registerKind(n)
    writer:setRegister(n, AVMTypes.intOf(writer, register, kind) .. change, "int")
end

for name in pairs(PUSHED_VALUES) do
    emit[name] = emitPushedValue
end

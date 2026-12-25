-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Conversions to a type, and questions about the type of a value. avm/emit/types.lua has the code
-- of each conversion.
local emit = AVMEmitter.opcodes

-- Opcodes that convert the top of the stack -> the type they convert to, as a multiname.
local CONVERSIONS = {
    convert_i = { name = "int" },     coerce_i = { name = "int" },
    convert_u = { name = "uint" },    coerce_u = { name = "uint" },
    convert_d = { name = "Number" },  coerce_d = { name = "Number" },
    convert_b = { name = "Boolean" }, coerce_b = { name = "Boolean" },
    coerce_s  = { name = "String" },
    coerce_o  = { name = "Object" },
}

local emitConversion

-- To any type of the file. A value that comes out as it was can still be carried.
function emit.coerce(writer, ins, unit)
    local multiname = unit:multiname(ins.a)
    local value, kind, info = writer:pop()
    local coerced, newKind = AVMTypes.coerce(writer, value, kind, info.isAtom, multiname)
    writer:push(coerced, newKind, {
        isPure = coerced == value and info.expression ~= nil,
        isAtom = info.isAtom, registers = info.registers, reads = info.reads,
        note = AVMTypes.noteOf(multiname) or info.note,
    })
end

-- String(value): null becomes "null", which it does not in coerce_s.
function emit.convert_s(writer)
    local value, kind, info = writer:pop()
    local source = AVMTypes.textOf(writer, value, kind)
    writer:pushResult(source, "str", AVMTypes.isPrimitive(kind), info)
end

function emit.astype(writer, ins, unit)
    local multiname = unit:multiname(ins.a)
    local value = writer:pop()
    local class = AVMNames.classOf(writer, unit, multiname)
    writer:push(("%s(%s, %s)"):format(writer:use("asType"), value, class), "object", {
        note = AVMTypes.noteOf(multiname),
    })
end

function emit.astypelate(writer)
    local class = writer:pop()
    local value = writer:pop()
    writer:push(("%s(%s, %s)"):format(writer:use("asType"), value, class), "object")
end

function emit.istype(writer, ins, unit)
    local value = writer:pop()
    local class = AVMNames.classOf(writer, unit, unit:multiname(ins.a))
    writer:push(("%s(%s, %s)"):format(writer:use("isType"), value, class), "bool")
end

function emit.istypelate(writer)
    local class = writer:pop()
    local value = writer:pop()
    writer:push(("%s(%s, %s)"):format(writer:use("isType"), value, class), "bool")
end

function emit.typeof(writer)
    local value = writer:pop()
    writer:push(("%s(%s)"):format(writer:use("typeName"), value), "str")
end

function emitConversion(writer, ins)
    local value, kind, info = writer:pop()
    local coerced, newKind = AVMTypes.coerce(writer, value, kind, info.isAtom,
        CONVERSIONS[ins.name])
    writer:pushResult(coerced, newKind, AVMTypes.isPrimitive(kind), info)
end

for name in pairs(CONVERSIONS) do
    emit[name] = emitConversion
end

-- instanceof looks at the prototypes, which here follow the classes.
emit.instanceof = emit.istypelate

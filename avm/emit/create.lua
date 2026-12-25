-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What makes new values: constructors, and the literals of objects, arrays, functions and classes.
local emit = AVMEmitter.opcodes

function emit.construct(writer, ins)
    local args = writer:popArguments(ins.a)
    local class, _, info = writer:pop()
    local classType = info.note and info.note.class
    local source = ("%s(%s)"):format(writer:use("construct"), AVMCode.list(class, args))
    writer:push(source, "instance", { note = classType and { type = classType } })
end

-- super(...), in a constructor.
function emit.constructsuper(writer, ins)
    local args = writer:popArguments(ins.a)
    local this = writer:popAtom()
    writer:line("super.init(%s)", AVMCode.list(this, args))
end

-- new object.Name(...), where the object is most of the time the global one that has the class.
function emit.constructprop(writer, ins, unit)
    local args = writer:popArguments(ins.b)
    local multiname = unit:multiname(ins.a)
    local obj, _, info = writer:popObject()
    local class
    if info.note and info.note.global == multiname then
        class = AVMNames.classOf(writer, unit, multiname)
    else
        class = AVMCode.member(AVMCode.receiver(obj), multiname.name)
    end
    local source = ("%s(%s)"):format(writer:use("construct"), AVMCode.list(class, args))
    writer:push(source, "instance", { note = { type = multiname } })
end

function emit.newfunction(writer, ins, unit)
    writer:push(("rt.newFunction(unit, %d, %s)"):format(ins.a, unit:scopeList()), "instance")
end

function emit.newobject(writer, ins)
    -- a name and a value for each property. A name that is no constant can be of any type.
    local _, values = writer:popArguments(ins.a * 2)
    local fields = {}
    for i = 1, #values, 2 do
        local key, value = values[i], values[i + 1]
        if key:sub(1, 1) ~= '"' then
            key = writer:use("keyOf") .. "(" .. key .. ")"
        end
        fields[#fields + 1] = ("[%s] = %s"):format(key, value)
    end

    writer:push(("%s({ %s }, %s)"):format(writer:use("setmetatable"), table.concat(fields, ", "),
        writer:use("ObjectTraits")), "instance")
end

-- An array counts from 0, and LuaJIT keeps that item with the others. `#` does not count it, hence
-- the length.
function emit.newarray(writer, ins)
    local _, values = writer:popArguments(ins.a)
    local source = "{ length = 0 }"
    if ins.a > 0 then
        -- a call at the end of the list would put in all its results: values have only one
        source = ("{ [0] = %s, length = %d, %s }"):format(
            values[1], ins.a, table.concat(values, ", ", 2))
    end
    writer:push(("%s(%s, %s)"):format(writer:use("setmetatable"), source,
        writer:use("ArrayTraits")), "instance", { note = { isArray = true } })
end

function emit.newclass(writer, ins, unit)
    local base = writer:pop()
    local source = ("rt.newClass(unit, %d, %s, %s)"):format(ins.a, base, unit:scopeList())
    writer:push(source, "instance")
end

-- Vector.<T>, the only type with a parameter.
function emit.applytype(writer, ins)
    local args = writer:popArguments(ins.a)
    writer:pop()
    writer:push(("rt.applyType(%s)"):format(args), "instance")
end

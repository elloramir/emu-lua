-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Calls. A method is a Lua function(this, ...) and `this` comes before the arguments, so
-- object.name(a) is `object:name(a)`.
local emit = AVMEmitter.opcodes

local memberCall, conversion

-- A value called as a function.
function emit.call(writer, ins)
    local args = writer:popArguments(ins.a)
    local this = writer:pop()
    local fn = writer:pop()
    writer:push(("%s(%s, %s)"):format(writer:use("call"), fn, AVMCode.list(this, args)))
end

function emit.callproperty(writer, ins, unit)
    writer:push(memberCall(writer, ins, unit))
end

-- Lua takes no expression as a statement, hence the assignment.
function emit.callpropvoid(writer, ins, unit)
    local source = memberCall(writer, ins, unit)
    writer:line("x = %s", source)
end

function emit.callsuper(writer, ins, unit)
    local args = writer:popArguments(ins.b)
    local this = writer:popAtom()
    local method = AVMCode.member("super.methods", unit:multiname(ins.a).name)
    writer:push(("%s(%s)"):format(method, AVMCode.list(this, args)))
end

-- The result goes to its slot and nothing reads it: a call is never carried, so its line stays.
function emit.callsupervoid(writer, ins, unit)
    emit.callsuper(writer, ins, unit)
    writer:pop()
end

-- The code of object.name(arguments), and the kind of its result.
function memberCall(writer, ins, unit)
    local count = ins.b
    local last = writer.slots[writer.height] -- what is known of the last argument
    local args, values = writer:popArguments(count)
    local multiname = unit:multiname(ins.a)
    if multiname.late then
        local key = AVMNames.popKey(writer, multiname)
        local obj = writer:popAtom()
        return ("rt.callLate(%s, %s)"):format(obj, AVMCode.list(key, args))
    end
    if multiname.lateSpace then
        writer:pop()
    end

    -- a definition of the domain: a function, or a type called to convert to it
    local obj, _, info = writer:popObject()
    local isGlobal = info.note and info.note.global == multiname
    if isGlobal and count == 1 and AVMTypes.isConversion(multiname) then
        return conversion(writer, values[1], last and last.kind, multiname)
    end
    if isGlobal then
        obj = AVMNames.globalHolder(writer, unit, multiname)
    else
        obj = AVMCode.receiver(obj)
    end

    -- Lua strings have a match of their own
    local name = multiname.name
    if name == "match" then
        return ("AVMString.match(%s)"):format(AVMCode.list(obj, args))
    end
    if AVMCode.isField(name) then
        return ("%s:%s(%s)"):format(obj, name, args)
    end

    -- object["my-name"](object, ...) has the object twice
    if isGlobal then
        writer:line("y = %s", obj)
        obj = "y"
    end
    return ("%s(%s)"):format(AVMCode.member(obj, name), AVMCode.list(obj, args))
end

-- int(value), String(value) and the like. Unlike a variable of type String, String(null) is a text.
function conversion(writer, value, kind, multiname)
    if multiname.name == "String" then
        return AVMTypes.textOf(writer, value, kind), "str"
    end
    return AVMTypes.coerce(writer, value, kind, false, multiname)
end

-- In the AVM2 callproplex calls the function with null as `this`; here it gets the object too.
emit.callproplex = emit.callproperty

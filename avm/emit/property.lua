-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Reading, writing and finding properties. avm/emit/names.lua decides what a name is.
--
-- `late` in a multiname is a name that is only known when the code runs, object[name], and
-- `lateSpace` the same of its namespace: both come from the stack. `isAttribute` is xml.@name.
local emit = AVMEmitter.opcodes

-- Pushes the object of the scope chain that has a name.
function emit.findpropstrict(writer, ins, unit)
    local multiname = unit:multiname(ins.a)
    if multiname.late or multiname.lateSpace then
        local key = AVMNames.popKey(writer, multiname)
        writer:push(("%s(unit, %s)"):format(writer:use("findLate"), key), "instance")
        return
    end

    local holder, note = AVMNames.scopeHolder(writer, unit, multiname)
    writer:push(holder, "instance", { isPure = true, isAtom = not note.global, note = note })
end

-- findpropstrict and getproperty in one.
function emit.getlex(writer, ins, unit)
    local multiname = unit:multiname(ins.a)
    local holder, note = AVMNames.scopeHolder(writer, unit, multiname)
    if note.global then
        local class = AVMNames.classOf(writer, unit, multiname)
        writer:push(class, nil, { note = { class = multiname } })
        return
    end
    AVMNames.pushMember(writer, unit, holder, note, multiname.name)
end

function emit.getproperty(writer, ins, unit)
    local multiname = unit:multiname(ins.a)
    if multiname.isAttribute then
        local key = AVMNames.popKey(writer, multiname)
        local obj = writer:popAtom()
        writer:push(("%s(%s, %s)"):format(writer:use("getAttribute"), obj, key), "object")
        return
    end
    if multiname.late then
        local key, keyKind = AVMNames.popKey(writer, multiname)
        local obj = writer:pop()
        local getter = AVMTypes.isNumber(keyKind) and "getIndex" or "getLate"
        writer:push(("%s(%s, %s)"):format(writer:use(getter), obj, key))
        return
    end
    if multiname.lateSpace then
        writer:pop()
    end

    -- a definition, right after the findpropstrict that found who has it
    local obj, kind, info = writer:popObject()
    local note = info.note
    if note and note.global == multiname then
        local class = AVMNames.classOf(writer, unit, multiname)
        writer:push(class, nil, { note = { class = multiname } })
        return
    end
    AVMNames.pushMember(writer, unit, obj, note, multiname.name, kind)
end

function emit.setproperty(writer, ins, unit)
    local multiname = unit:multiname(ins.a)
    local value, kind, info = writer:popAtom()
    if multiname.isAttribute then
        local key = AVMNames.popKey(writer, multiname)
        local obj = writer:popAtom()
        writer:line("%s(%s, %s, %s)", writer:use("setAttribute"), obj, key, value)
        return
    end
    if multiname.late then
        local key, keyKind = AVMNames.popKey(writer, multiname)
        local obj = writer:pop()
        local setter = AVMTypes.isNumber(keyKind) and "setIndex" or "setLate"
        writer:line("%s(%s, %s, %s)", writer:use(setter), obj, key, value)
        return
    end
    if multiname.lateSpace then
        writer:pop()
    end

    local obj, _, objInfo = writer:popObject()
    AVMNames.storeMember(writer, obj, objInfo.note, multiname.name, value, kind, info.isAtom)
end

function emit.deleteproperty(writer, ins, unit)
    local key = AVMNames.popKey(writer, unit:multiname(ins.a))
    local obj = writer:pop()
    writer:push(("%s(%s, %s)"):format(writer:use("delete"), obj, key), "bool")
end

emit["in"] = function(writer)
    local obj = writer:pop()
    local name = writer:pop()
    writer:push(("%s(%s, %s)"):format(writer:use("hasProperty"), obj, name), "bool")
end

function emit.getsuper(writer, ins, unit)
    local key = AVMNames.popKey(writer, unit:multiname(ins.a))
    local this = writer:popAtom()
    writer:push(("rt.getSuper(super, %s, %s)"):format(this, key))
end

function emit.setsuper(writer, ins, unit)
    local value = writer:pop()
    local key = AVMNames.popKey(writer, unit:multiname(ins.a))
    local this = writer:popAtom()
    writer:line("rt.setSuper(super, %s, %s, %s)", this, key, value)
end

-- getslot reads a variable by its number. If the traits of the object are known, the number gives
-- its name, and it is read like any property.
function emit.getslot(writer, ins, unit)
    local obj, kind, info = writer:popAtom()
    local traits = info.note and info.note.traits
    local name = traits and traits.slotNames[ins.a]
    if name then
        AVMNames.pushMember(writer, unit, obj, info.note, name, kind)
        return
    end
    writer:push(("rt.getSlot(%s, %d)"):format(obj, ins.a))
end

function emit.setslot(writer, ins)
    local value, kind, info = writer:popAtom()
    local obj, _, objInfo = writer:popAtom()
    local traits = objInfo.note and objInfo.note.traits
    local name = traits and traits.slotNames[ins.a]
    if name then
        AVMNames.storeMember(writer, obj, objInfo.note, name, value, kind, info.isAtom)
        return
    end
    writer:line("rt.setSlot(%s, %d, %s)", obj, ins.a, value)
end

function emit.getglobalslot(writer, ins, unit)
    emit.getglobalscope(writer, ins, unit)
    emit.getslot(writer, ins, unit)
end

function emit.setglobalslot(writer, ins, unit)
    local value = writer:popAtom()
    emit.getglobalscope(writer, ins, unit)
    local global = writer:pop()
    writer:line("rt.setSlot(%s, %d, %s)", global, ins.a, value)
end

-- Opcodes this machine does not tell apart: findproperty gives no error for a name nothing has, and
-- only initproperty can set a constant.
emit.findproperty = emit.findpropstrict
emit.initproperty = emit.setproperty

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- How the names in the code of a method become Lua: which object of the scope chain has a name, and
-- how a property of an object is read and written. What the classes already tell is settled while
-- compiling: `rootClass` in a method of a class that has it is `r0.rootClass`, with no search left
-- for when it runs.
--
-- What is known of a value besides its kind is its note, a table that goes with it on the stack of
-- AVMWriter and in its registers. All the fields are optional:
--   type      multiname of its class
--   class     multiname of the class that the value itself is
--   traits    its traits (avm/class.lua), or what they were found to be from the two above
--   global    multiname of a definition: the value is the global object that has it
--   isArray   it is an Array made in this method
AVMNames = {}

local resolve, throughWiths

-- Pops what `multiname` has on the stack, and answers the key of the property as code, and the kind
-- of a key that came from the stack.
function AVMNames.popKey(writer, multiname)
    local key, kind
    if multiname.late then
        key, kind = writer:popAtom()
    else
        key = AVMCode.quote(multiname.name)
    end
    if multiname.lateSpace then
        writer:pop() -- the namespace: a property is found by its name alone
    end
    return key, kind
end

-- Pushes obj.name. `obj` is an atom, or a global object that was just found, which
-- can be written twice; `note` and `objKind` are what is known of it.
function AVMNames.pushMember(writer, unit, obj, note, name, objKind)
    note = resolve(unit, note)
    local traits = note and note.traits
    local memberKind = traits and traits.kinds[name]
    local source = AVMCode.member(AVMCode.receiver(obj), name)

    if memberKind == "slot" then
        local slotType = traits.slotTypes[name]
        writer:push(source, AVMTypes.kindOf(slotType), { note = AVMTypes.noteOf(slotType) })
        return
    end
    if memberKind == "getter" then
        writer:push(source)
        return
    end

    -- a string has no fields to ask for it
    if name == "length" then
        if note and note.isArray then
            writer:push(source, "int")
        elseif objKind == "str" then
            writer:push(("%s(%s)"):format(writer:use("textLength"), obj), "int")
        else
            writer:push(("%s(%s)"):format(writer:use("getLength"), obj))
        end
        return
    end

    -- nothing says it is a plain field, so it can be a method: a script gets it bound to the
    -- object. It is one expression because the value can take the register the object is in.
    local quoted = AVMCode.quote(name)
    writer:push(("%s(%s, %s, %s)"):format(writer:use("bound"), source, obj, quoted))
end

-- Writes obj.name = value. `kind` and `isAtom` are what is known of the value. Unlike pushMember,
-- it does not look for the class of a note without traits: until something else filled them, the
-- store goes through AVMRuntime.set, which finds the slot or the setter when it runs.
function AVMNames.storeMember(writer, obj, note, name, value, kind, isAtom)
    local traits = note and note.traits
    if traits and traits.kinds[name] == "slot" then
        value = AVMTypes.coerce(writer, value, kind, isAtom, traits.slotTypes[name])
    elseif not traits or not traits.setters[name] then
        -- nothing says what it is, so that is found out when it runs
        writer:line("%s(%s, %s, %s)", writer:use("set"), obj, AVMCode.quote(name), value)
        return
    end
    writer:line("%s = %s", AVMCode.member(AVMCode.receiver(obj), name), value)
end

-- The code of the object of the scope chain that has a name, and its note. What nothing has is
-- looked for again when the code runs: its file may not be loaded yet.
function AVMNames.scopeHolder(writer, unit, multiname)
    local name = multiname.name

    -- the scopes of the method, from the innermost out. The object of a `with` can have any name,
    -- so each one on the way is asked when the code runs.
    local withs = ""
    for depth = unit.depth, 1, -1 do
        local scope = unit.scopes[depth]
        local traits = scope.note and scope.note.traits
        if scope.isWith then
            withs = withs .. ("%s(%s, %s) and %s or "):format(writer:use("hasProperty"),
                scope.expression, AVMCode.quote(name), scope.expression)
        elseif traits and traits.kinds[name] then
            return throughWiths(withs, scope.expression, scope.note)
        end
    end

    -- the ones it was made with. A global object that is alone there is left to the domain.
    local outer = unit.outer
    for i = #outer, 1, -1 do
        local traits = getmetatable(outer[i])
        if traits and traits.kinds[name] and #outer > 1 then
            return throughWiths(withs, unit:outerName(i), { traits = traits })
        end
    end

    -- the definitions of the domain
    local holder = AVMNames.globalHolder(writer, unit, multiname)
    return throughWiths(withs, holder, { global = multiname })
end

-- The code of the global object that has a definition, kept in H once it is found.
function AVMNames.globalHolder(writer, unit, multiname)
    local index = unit:indexOf(multiname)
    return ("(H[%d] or %s(unit, %d))"):format(index, writer:use("holder"), index)
end

-- The code of the value of a definition, kept in C the first time it is a class.
function AVMNames.classOf(writer, unit, multiname)
    local index = unit:indexOf(multiname)
    return ("(C[%d] or %s(unit, %d))"):format(index, writer:use("definition"), index)
end

-- Fills the traits of a note from its class, once the class exists.
function resolve(unit, note)
    if not note or note.traits then
        return note
    end
    if note.class then
        local class = unit.domain:known(note.class)
        note.traits = class and getmetatable(class)
    elseif note.type then
        local class = unit.domain:known(note.type)
        note.traits = class and AVMClass.traitsOf(class)
    end
    return note
end

-- `holder` when none of the objects in `withs` has the name. Then nothing is known of the result.
function throughWiths(withs, holder, note)
    if withs == "" then
        return holder, note
    end
    return "(" .. withs .. holder .. ")", {}
end

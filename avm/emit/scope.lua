-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The scope chain: the objects where a name with nothing before it is looked for. Its length at
-- every instruction is known (avm/decoder.lua), so scope n of a method is the local c<n>, and
-- unit.scopes says what is known of it: { expression, note, isWith }.
local emit = AVMEmitter.opcodes

function emit.pushscope(writer, _, unit)
    local value, _, info = writer:popAtom()
    unit.depth = unit.depth + 1
    local scope = { expression = value, note = info.note }
    unit.scopes[unit.depth] = scope

    -- `this` stays in its register, and needs no copy
    if value ~= writer:register(0) then
        scope.expression = "c" .. unit.depth
        writer:line("%s = %s", scope.expression, value)
    end
end

function emit.pushwith(writer, ins, unit)
    emit.pushscope(writer, ins, unit)
    unit.scopes[unit.depth].isWith = true
end

function emit.popscope(_, _, unit)
    unit.depth = unit.depth - 1
end

function emit.getscopeobject(writer, ins, unit)
    local scope = unit.scopes[ins.a + 1]
    writer:push(scope.expression, "instance", { isPure = true, isAtom = true, note = scope.note })
end

-- The bottom of the chain: of the one the method was made with, or of its own when there is none.
function emit.getglobalscope(writer, _, unit)
    if #unit.outer == 0 then
        emit.getscopeobject(writer, { a = 0 }, unit)
        return
    end
    writer:push(unit:outerName(1), "instance", {
        isPure = true, isAtom = true, note = { traits = getmetatable(unit.outer[1]) },
    })
end

-- The object with the variables a method shares with its closures.
function emit.newactivation(writer, _, unit)
    local traits = unit:activation()
    writer:push(writer:use("allocate") .. "(unit.activationTraits)", "instance", {
        note = { traits = traits },
    })
end

-- The object with the variable of a catch.
function emit.newcatch(writer, ins, unit)
    local index = ins.a + 1
    local traits = unit:catchTraits(index)
    writer:push(("%s(unit.caught[%d])"):format(writer:use("allocate"), index), "instance", {
        note = { traits = traits },
    })
end

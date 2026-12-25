-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- for..in and for each..in. The position of a loop is a number for an array, and for anything else
-- an object with the names it had when the loop started (avm/runtime/loops.lua).
local emit = AVMEmitter.opcodes

-- Moves to the next item: the object is in register `a` and the position in register `b`, 0 before
-- the first. Pushes whether there is one.
function emit.hasnext2(writer, ins)
    writer:touch(ins.a)
    writer:touch(ins.b)
    local obj, position = writer:register(ins.a), writer:register(ins.b)
    writer:line("%s, %s, x = %s(%s, %s)", obj, position, writer:use("nextItem"), obj, position)

    -- nothing is known of what the two registers hold now
    writer:setRegisterKind(ins.a, nil)
    writer:setRegisterKind(ins.b, nil)
    writer:setRegisterNote(ins.a, nil)
    writer:setRegisterNote(ins.b, nil)
    writer:push("x", "bool")
end

function emit.nextname(writer)
    local position = writer:pop()
    writer:pop() -- the object: the position knows the names
    writer:push(("%s(%s)"):format(writer:use("itemName"), position))
end

function emit.nextvalue(writer)
    local position = writer:pop()
    local obj = writer:pop()
    writer:push(("%s(%s, %s)"):format(writer:use("itemValue"), obj, position))
end

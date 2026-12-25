-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- First step of running a method: its bytes as a list of instructions, and the height of the
-- operand stack before each one. avm/opcodes.lua says how each opcode is read and what it does to
-- the stack.
--
-- An instruction is { op, name, a, b }: the byte and the name of the opcode, and its operands. In a
-- branch, `a` is the number of the instruction it goes to; in a lookupswitch, `a` is the default
-- and `b` the list of the cases.
--
-- The compiler of ActionScript only writes code whose stack has one height at every instruction,
-- whatever the way there (the player refuses any other). That is what lets avm/compiler.lua hold
-- each slot of the stack in a local.
--
-- Reference: AVM2 Overview (Adobe), chapter 5 for the bytes of each instruction:
-- https://web.archive.org/web/2020/https://www.adobe.com/content/dam/acom/en/devnet/pdf/avm2overview.pdf
AVMDecoder = {}

local readInstructions, readOperands, resolveBranches, resolveHandlers, targetAt
local instructionAt, findHeights, stackEffect, reachNext, reach, readS24

-- The instructions of `body` (of `data`, an Abc.read result), or nil and why when they can not be
-- made sense of:
--   code      { ins... }
--   heights   { [i] = height of the stack before instruction i }, nil for one that no path gets to
--   scopes    { [i] = how many scopes the method has pushed before instruction i }
--   handlers  { { from, to, target, type, name } }: what is thrown in [from, to) is caught at
--             target, when it is of the type (a multiname, nil for anything)
--   targets   { [i] = true } for the instructions that something jumps to
function AVMDecoder.decode(data, body)
    local decoded = {
        code = {}, heights = {}, scopes = {}, handlers = {}, targets = {},
    }

    local indexAt = readInstructions(decoded, data.bytes, body)
    resolveBranches(decoded, indexAt, body.len)
    resolveHandlers(decoded, body.exceptions, indexAt, body.len)

    local problem = findHeights(decoded, data.pool.multinames)
    if problem then
        return nil, problem
    end
    return decoded
end

-- Fills the code, in which branches are still byte offsets, and answers `indexAt`: the byte offset
-- where an instruction starts -> its number. Offsets count from 0 at the start of the code.
function readInstructions(decoded, bytes, body)
    local code, indexAt = decoded.code, {}
    local reader = AbcReader(bytes, body.pos)
    local stop = body.pos + body.len

    while reader.pos < stop do
        local offset = reader.pos - body.pos
        indexAt[offset] = #code + 1

        -- a byte that is no opcode we know is taken as one without operands: it only matters if the
        -- code gets there
        local op = reader:u8()
        local ins = { op = op }
        local opcode = AVMOpcodes[op]
        if opcode then
            ins.name = opcode.name
            ins.a = opcode.a
            readOperands(reader, ins, opcode.operands, offset, body.pos)
        end
        code[#code + 1] = ins
    end

    -- a branch can go to the end of the code, which counts as one more instruction
    indexAt[body.len] = #code + 1
    return indexAt
end

-- The operands of the instruction at `offset`, in a code that starts at `origin` of the bytes.
function readOperands(reader, ins, operands, offset, origin)
    if operands == "" then
        return
    end

    -- a branch counts from the instruction after it
    if operands == "s" then
        local distance = readS24(reader)
        ins.a = reader.pos - origin + distance
        return
    end

    -- a lookupswitch counts from itself, and has the number of its last case, not their count
    if operands == "x" then
        ins.a = offset + readS24(reader)
        ins.b = {}
        for case = 0, reader:u30() do
            ins.b[case + 1] = offset + readS24(reader)
        end
        return
    end

    -- only `debug` has more than two operands, and nothing uses them
    local values = {}
    for i = 1, #operands do
        if operands:sub(i, i) == "u" then
            values[i] = reader:u30()
        else
            values[i] = reader:u8()
        end
    end
    ins.a, ins.b = values[1], values[2]
end

-- Turns the byte offsets that branches go to into numbers of instructions, noting them as targets.
function resolveBranches(decoded, indexAt, length)
    for _, ins in ipairs(decoded.code) do
        local opcode = AVMOpcodes[ins.op]
        local operands = opcode and opcode.operands
        if operands == "s" or operands == "x" then
            ins.a = targetAt(decoded, indexAt, ins.a, length)
        end
        if operands == "x" then
            for case, offset in ipairs(ins.b) do
                ins.b[case] = targetAt(decoded, indexAt, offset, length)
            end
        end
    end
end

-- The instruction a jump to `offset` goes to, noted as a target.
function targetAt(decoded, indexAt, offset, length)
    local target = instructionAt(indexAt, offset, length)
    decoded.targets[target] = true
    return target
end

function resolveHandlers(decoded, exceptions, indexAt, length)
    for i, exception in ipairs(exceptions) do
        decoded.handlers[i] = {
            from = instructionAt(indexAt, exception.from, length),
            to = instructionAt(indexAt, exception.to, length),
            target = targetAt(decoded, indexAt, exception.target, length),
            type = exception.type,
            name = exception.name,
        }
    end
end

-- The instruction that starts at a byte offset, or the first one after it. Past the end of the
-- code, its end.
function instructionAt(indexAt, offset, length)
    for candidate = offset, length do
        if indexAt[candidate] then
            return indexAt[candidate]
        end
    end
    return indexAt[length]
end

-- Fills the heights by following every path of the code from its entries: the first instruction,
-- with an empty stack, and the handlers, with only the exception on it. Answers why when it can not
-- be done: the code uses an opcode that is not supported, or its paths do not agree.
function findHeights(decoded, multinames)
    -- the entries, whose heights are known
    local code, heights = decoded.code, decoded.heights
    local pending = { 1 }
    heights[1], decoded.scopes[1] = 0, 0
    for _, handler in ipairs(decoded.handlers) do
        if handler.target <= #code and heights[handler.target] == nil then
            heights[handler.target], decoded.scopes[handler.target] = 1, 0
            pending[#pending + 1] = handler.target
        end
    end

    -- follow the code from each one; an instruction is pending once, when it gets its height
    while #pending > 0 do
        local i = table.remove(pending)
        local pops, pushes = stackEffect(code[i], multinames)
        if not pops then
            return ("opcode 0x%02x"):format(code[i].op)
        end
        if heights[i] < pops then
            return "stack under its bottom"
        end

        local height = heights[i] - pops + pushes
        local scope = decoded.scopes[i] + (AVMOpcodes[code[i].op].scopes or 0)
        if not reachNext(decoded, pending, i, height, scope) then
            return "stack heights that do not agree"
        end
    end
    return nil
end

-- How many values `ins` takes from the stack and how many it puts on it; nil when it is not
-- supported.
function stackEffect(ins, multinames)
    local opcode = AVMOpcodes[ins.op]
    if not opcode or not opcode.pops then
        return nil
    end

    local pops = opcode.pops
    if opcode.argCount then
        pops = pops + ins[opcode.argCount] * (opcode.argSize or 1)
    end

    -- a multiname that is only known when the code runs has its name, its namespace or both on the
    -- stack
    local multiname = opcode.takesName and multinames[ins.a]
    if multiname and multiname.late then
        pops = pops + 1
    end
    if multiname and multiname.lateSpace then
        pops = pops + 1
    end
    return pops, opcode.pushes
end

-- Gives the height of the stack after instruction `i` to every instruction that can come next.
-- False when one of them already has another height.
function reachNext(decoded, pending, i, height, scope)
    local ins = decoded.code[i]
    local opcode = AVMOpcodes[ins.op]

    local isBranch = opcode.operands == "s" or opcode.operands == "x"
    if isBranch and not reach(decoded, pending, ins.a, height, scope) then
        return false
    end
    if opcode.operands == "x" then
        for _, target in ipairs(ins.b) do
            if not reach(decoded, pending, target, height, scope) then
                return false
            end
        end
    end
    return opcode.ends or reach(decoded, pending, i + 1, height, scope)
end

function reach(decoded, pending, i, height, scope)
    if i > #decoded.code then
        return true
    end

    local heights = decoded.heights
    if heights[i] == nil then
        heights[i], decoded.scopes[i] = height, scope
        pending[#pending + 1] = i
        return true
    end
    return heights[i] == height
end

-- A signed 24-bit integer, the low byte first: only branches have it.
function readS24(reader)
    local low, middle, high = reader:u8(), reader:u8(), reader:u8()
    local value = low + middle * 0x100 + high * 0x10000
    if value >= 0x800000 then
        value = value - 0x1000000
    end
    return value
end

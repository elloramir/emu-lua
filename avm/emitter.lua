-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The table that translates the AVM2 into Lua: AVMEmitter.opcodes has a function(writer, ins, unit)
-- for each opcode, by name (avm/opcodes.lua). It writes, to an AVMWriter, the lines that do to the
-- locals of the function what the instruction does to the stack and the registers. The writer is at
-- the height of the stack before the instruction, and `unit` (avm/unit.lua) is what is being
-- compiled. The functions are in avm/emit/, a file for each family of instructions.
--
-- The names in the code that is written:
--   r<n>, s<n>     register n (r0 is `this`) and slot n of the stack; R[n] and P[n] when they are
--                  in tables (see avm/compiler.lua)
--   x, y           scratch locals every method has
--   c<n>, o<n>     the scopes the method pushed, and the ones it was made with, which come in the
--                  list `outer`
--   C, H           the definitions it names: C[i] is the value, H[i] the global object that has it
--   unit           the AVMUnit, for what is looked up when the code runs
--   super          the traits of the class above the one of the method
--   L<n>           label of instruction n; L<n>_<k> and Skip<k> are of avm/longjumps.lua
--   run, start, caught, pc, ok, result   of a method with try blocks (TRY_FOOTER in the compiler)
--   rt, V          AVMRuntime and AVMValues
--   AVMString      the global itself, for the `match` of strings
-- and the other names are the HELPERS of avm/compiler.lua.
--
-- The order of push() and pop() is the order of the stack in the reference: what was pushed last is
-- popped first. Reference: AVM2 Overview (Adobe), chapter 5, "AVM2 instructions":
-- https://web.archive.org/web/2020/https://www.adobe.com/content/dam/acom/en/devnet/pdf/avm2overview.pdf
AVMEmitter = {}

AVMEmitter.opcodes = {} -- name of the opcode -> function(writer, ins, unit)

-- Opcodes that do nothing here: debugging, the namespaces of XML, labels, and a conversion to any
-- type. The last two are checks that are not made: convert_o throws for null and undefined, and
-- checkfilter for what is not XML.
local IGNORED = {
    "nop", "label", "bkpt", "bkptline", "debug", "debugline", "debugfile", "dxns", "coerce_a",
    "convert_o", "checkfilter",
}

local emitNothing

function emitNothing()
end

for _, name in ipairs(IGNORED) do
    AVMEmitter.opcodes[name] = emitNothing
end

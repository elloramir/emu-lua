-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The instruction set of the AVM2: AVMOpcodes[byte] is the entry of an opcode, nil for a byte that
-- is none we know. Everything the decoder has to know about an instruction is here; what it does is
-- in avm/emit/, by name.
--
-- An entry is { name, operands, pops, pushes, a, takesName, argCount, argSize,
-- scopes, ends }:
--   operands    how the bytes after the opcode are read, a letter for each operand
--               (u = u30, b = byte, s = s24 branch offset, x = the offsets of a lookupswitch)
--   pops        values taken from the operand stack, besides those of takesName and argCount
--               (nil: the opcode is not supported)
--   pushes      values put on it
--   a           the first operand, for opcodes that have it built in: getlocal_0 is getlocal, a = 0
--   takesName   operand `a` is a multiname, which can have its name and namespace on the stack
--   argCount    the operand ("a" or "b") that counts the arguments on the stack
--   argSize     values an argument takes, when it is not 1
--   scopes      what it adds to the length of the scope chain, when it changes it
--   ends        the code does not go on to the next instruction
--
-- Reference: AVM2 Overview (Adobe), chapter 5, "AVM2 instructions", which has these names, operands
-- and stacks:
-- https://web.archive.org/web/2020/https://www.adobe.com/content/dam/acom/en/devnet/pdf/avm2overview.pdf
AVMOpcodes = {}

-- { byte, name, operands, pops, pushes, the other fields }
local ROWS = {
    -- control flow; a branch pops what it tests
    { 0x02, "nop",            "",     0, 0 },
    { 0x09, "label",          "",     0, 0 },
    { 0x0c, "ifnlt",          "s",    2, 0 },
    { 0x0d, "ifnle",          "s",    2, 0 },
    { 0x0e, "ifngt",          "s",    2, 0 },
    { 0x0f, "ifnge",          "s",    2, 0 },
    { 0x10, "jump",           "s",    0, 0, ends = true },
    { 0x11, "iftrue",         "s",    1, 0 },
    { 0x12, "iffalse",        "s",    1, 0 },
    { 0x13, "ifeq",           "s",    2, 0 },
    { 0x14, "ifne",           "s",    2, 0 },
    { 0x15, "iflt",           "s",    2, 0 },
    { 0x16, "ifle",           "s",    2, 0 },
    { 0x17, "ifgt",           "s",    2, 0 },
    { 0x18, "ifge",           "s",    2, 0 },
    { 0x19, "ifstricteq",     "s",    2, 0 },
    { 0x1a, "ifstrictne",     "s",    2, 0 },
    { 0x1b, "lookupswitch",   "x",    1, 0, ends = true },
    { 0x47, "returnvoid",     "",     0, 0, ends = true },
    { 0x48, "returnvalue",    "",     1, 0, ends = true },
    { 0x03, "throw",          "",     1, 0, ends = true },

    -- constants
    { 0x20, "pushnull",       "",     0, 1 },
    { 0x21, "pushundefined",  "",     0, 1 },
    { 0x24, "pushbyte",       "b",    0, 1 },
    { 0x25, "pushshort",      "u",    0, 1 },
    { 0x26, "pushtrue",       "",     0, 1 },
    { 0x27, "pushfalse",      "",     0, 1 },
    { 0x28, "pushnan",        "",     0, 1 },
    { 0x2c, "pushstring",     "u",    0, 1 },
    { 0x2d, "pushint",        "u",    0, 1 },
    { 0x2e, "pushuint",       "u",    0, 1 },
    { 0x2f, "pushdouble",     "u",    0, 1 },
    { 0x31, "pushnamespace",  "u",    0, 1 },

    -- the stack itself; dup and swap are listed by what they change, not by what they look at
    { 0x29, "pop",            "",     1, 0 },
    { 0x2a, "dup",            "",     0, 1 },
    { 0x2b, "swap",           "",     0, 0 },

    -- registers
    { 0x62, "getlocal",       "u",    0, 1 },
    { 0x63, "setlocal",       "u",    1, 0 },
    { 0x08, "kill",           "u",    0, 0 },
    { 0xd0, "getlocal",       "",     0, 1, a = 0 },
    { 0xd1, "getlocal",       "",     0, 1, a = 1 },
    { 0xd2, "getlocal",       "",     0, 1, a = 2 },
    { 0xd3, "getlocal",       "",     0, 1, a = 3 },
    { 0xd4, "setlocal",       "",     1, 0, a = 0 },
    { 0xd5, "setlocal",       "",     1, 0, a = 1 },
    { 0xd6, "setlocal",       "",     1, 0, a = 2 },
    { 0xd7, "setlocal",       "",     1, 0, a = 3 },

    -- the scope chain
    { 0x1c, "pushwith",       "",     1, 0, scopes = 1 },
    { 0x30, "pushscope",      "",     1, 0, scopes = 1 },
    { 0x1d, "popscope",       "",     0, 0, scopes = -1 },
    { 0x64, "getglobalscope", "",     0, 1 },
    { 0x65, "getscopeobject", "b",    0, 1 },
    { 0x57, "newactivation",  "",     0, 1 },
    { 0x5a, "newcatch",       "u",    0, 1 },

    -- properties
    { 0x5d, "findpropstrict", "u",    0, 1, takesName = true },
    { 0x5e, "findproperty",   "u",    0, 1, takesName = true },
    { 0x60, "getlex",         "u",    0, 1 },
    { 0x66, "getproperty",    "u",    1, 1, takesName = true },
    { 0x61, "setproperty",    "u",    2, 0, takesName = true },
    { 0x68, "initproperty",   "u",    2, 0, takesName = true },
    { 0x59, "getdescendants", "u",    1, 1, takesName = true },
    { 0x6a, "deleteproperty", "u",    1, 1, takesName = true },
    { 0x04, "getsuper",       "u",    1, 1, takesName = true },
    { 0x05, "setsuper",       "u",    2, 0, takesName = true },
    { 0x6c, "getslot",        "u",    1, 1 },
    { 0x6d, "setslot",        "u",    2, 0 },
    { 0x6e, "getglobalslot",  "u",    0, 1 },
    { 0x6f, "setglobalslot",  "u",    1, 0 },

    -- calls and constructors
    { 0x41, "call",           "u",    2, 1, argCount = "a" },
    { 0x46, "callproperty",   "uu",   1, 1, takesName = true, argCount = "b" },
    { 0x4c, "callproplex",    "uu",   1, 1, takesName = true, argCount = "b" },
    { 0x4f, "callpropvoid",   "uu",   1, 0, takesName = true, argCount = "b" },
    { 0x45, "callsuper",      "uu",   1, 1, takesName = true, argCount = "b" },
    { 0x4e, "callsupervoid",  "uu",   1, 0, takesName = true, argCount = "b" },
    { 0x42, "construct",      "u",    1, 1, argCount = "a" },
    { 0x49, "constructsuper", "u",    1, 0, argCount = "a" },
    { 0x4a, "constructprop",  "uu",   1, 1, takesName = true, argCount = "b" },

    -- new values; newobject takes a name and a value for each property
    { 0x40, "newfunction",    "u",    0, 1 },
    { 0x55, "newobject",      "u",    0, 1, argCount = "a", argSize = 2 },
    { 0x56, "newarray",       "u",    0, 1, argCount = "a" },
    { 0x58, "newclass",       "u",    1, 1 },
    { 0x53, "applytype",      "u",    1, 1, argCount = "a" },

    -- conversions and types
    { 0x70, "convert_s",      "",     1, 1 },
    { 0x73, "convert_i",      "",     1, 1 },
    { 0x74, "convert_u",      "",     1, 1 },
    { 0x75, "convert_d",      "",     1, 1 },
    { 0x76, "convert_b",      "",     1, 1 },
    { 0x77, "convert_o",      "",     1, 1 },
    { 0x80, "coerce",         "u",    1, 1 },
    { 0x81, "coerce_b",       "",     1, 1 },
    { 0x82, "coerce_a",       "",     1, 1 },
    { 0x83, "coerce_i",       "",     1, 1 },
    { 0x84, "coerce_d",       "",     1, 1 },
    { 0x85, "coerce_s",       "",     1, 1 },
    { 0x88, "coerce_u",       "",     1, 1 },
    { 0x89, "coerce_o",       "",     1, 1 },
    { 0x86, "astype",         "u",    1, 1 },
    { 0x87, "astypelate",     "",     2, 1 },
    { 0x95, "typeof",         "",     1, 1 },
    { 0x78, "checkfilter",    "",     1, 1 },
    { 0x71, "esc_xelem",      "",     1, 1 },
    { 0x72, "esc_xattr",      "",     1, 1 },
    { 0xb2, "istype",         "u",    1, 1 },
    { 0xb1, "instanceof",     "",     2, 1 },
    { 0xb3, "istypelate",     "",     2, 1 },

    -- arithmetic
    { 0x90, "negate",         "",     1, 1 },
    { 0x91, "increment",      "",     1, 1 },
    { 0x93, "decrement",      "",     1, 1 },
    { 0xc0, "increment_i",    "",     1, 1 },
    { 0xc1, "decrement_i",    "",     1, 1 },
    { 0xc4, "negate_i",       "",     1, 1 },
    { 0x92, "inclocal",       "u",    0, 0 },
    { 0x94, "declocal",       "u",    0, 0 },
    { 0xc2, "inclocal_i",     "u",    0, 0 },
    { 0xc3, "declocal_i",     "u",    0, 0 },
    { 0xa0, "add",            "",     2, 1 },
    { 0xa1, "subtract",       "",     2, 1 },
    { 0xa2, "multiply",       "",     2, 1 },
    { 0xa3, "divide",         "",     2, 1 },
    { 0xa4, "modulo",         "",     2, 1 },
    { 0xc5, "add_i",          "",     2, 1 },
    { 0xc6, "subtract_i",     "",     2, 1 },
    { 0xc7, "multiply_i",     "",     2, 1 },

    -- bits, comparisons and logic
    { 0x96, "not",            "",     1, 1 },
    { 0x97, "bitnot",         "",     1, 1 },
    { 0xa5, "lshift",         "",     2, 1 },
    { 0xa6, "rshift",         "",     2, 1 },
    { 0xa7, "urshift",        "",     2, 1 },
    { 0xa8, "bitand",         "",     2, 1 },
    { 0xa9, "bitor",          "",     2, 1 },
    { 0xaa, "bitxor",         "",     2, 1 },
    { 0xab, "equals",         "",     2, 1 },
    { 0xac, "strictequals",   "",     2, 1 },
    { 0xad, "lessthan",       "",     2, 1 },
    { 0xae, "lessequals",     "",     2, 1 },
    { 0xaf, "greaterthan",    "",     2, 1 },
    { 0xb0, "greaterequals",  "",     2, 1 },
    { 0xb4, "in",             "",     2, 1 },

    -- for..in and for each..in loops
    { 0x32, "hasnext2",       "uu",   0, 1 },
    { 0x1e, "nextname",       "",     2, 1 },
    { 0x23, "nextvalue",      "",     2, 1 },

    -- debugging, and the default namespace of XML: they do nothing
    { 0x01, "bkpt",           "",     0, 0 },
    { 0xf2, "bkptline",       "u",    0, 0 },
    { 0xef, "debug",          "bubu", 0, 0 },
    { 0xf0, "debugline",      "u",    0, 0 },
    { 0xf1, "debugfile",      "u",    0, 0 },
    { 0x06, "dxns",           "u",    0, 0 },
    { 0x07, "dxnslate",       "",     1, 0 },

    -- known only by their operands, so the code after them is still read right: a method that
    -- reaches one fails
    { 0x1f, "hasnext",        "" },
    { 0x35, "li8",            "" },
    { 0x36, "li16",           "" },
    { 0x37, "li32",           "" },
    { 0x38, "lf32",           "" },
    { 0x39, "lf64",           "" },
    { 0x3a, "si8",            "" },
    { 0x3b, "si16",           "" },
    { 0x3c, "si32",           "" },
    { 0x3d, "sf32",           "" },
    { 0x3e, "sf64",           "" },
    { 0x43, "callmethod",     "uu" },
    { 0x44, "callstatic",     "uu" },
    { 0x5f, "finddef",        "u" },
}

for _, row in ipairs(ROWS) do
    AVMOpcodes[row[1]] = {
        name = row[2],
        operands = row[3],
        pops = row[4],
        pushes = row[5],
        a = row.a,
        takesName = row.takesName,
        argCount = row.argCount,
        argSize = row.argSize,
        scopes = row.scopes,
        ends = row.ends,
    }
end

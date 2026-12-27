-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The functions of native/, as C libraries of the FFI: Native has those of emucore.so, and ffi.C
-- those of the program itself (native/emu_lua.h). Their declarations are the headers of C, that
-- the program has inside.
-- Reference: https://luajit.org/ext_ffi_api.html
ffi = require("ffi")

ffi.cdef("const char *emulua_declarations(void);")

-- without the lines of the preprocessor
local declarations = "\n" .. ffi.string(ffi.C.emulua_declarations())
declarations = declarations:gsub("\n#[^\n]*", "\n")
ffi.cdef(declarations)

-- it is beside the program, which already has it open
local folder = ffi.string(ffi.C.emulua_data()):match("^(.*)/")
Native = ffi.load(folder .. (ffi.os == "Windows" and "/emucore.dll" or "/emucore.so"))

// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// What the program itself gives to its Lua code, through ffi.C. It is apart from emucore.so because
// it needs LuaJIT, and emucore.so does not. platform/native.lua hands this file to ffi.cdef too, so
// the rules of emu_core.h are also for it.
#pragma once

// This file and emu_core.h, as text: the declarations are always those of what was compiled.
const char *emulua_declarations(void);

// The folder with the Lua files, that is beside the program. No / at the end.
const char *emulua_data(void);

// A thread with a Lua state of its own. It runs the file `path` of that folder, which gets `text`,
// `a` and `b` as its arguments.
typedef struct emulua_thread emulua_thread;

emulua_thread *emulua_thread_start(const char *path, const char *text, void *a, void *b);
const char *emulua_thread_error(emulua_thread *thread); // NULL while there is none
void emulua_thread_wait(emulua_thread *thread);

// Ends the program and starts it again with `argument`.
void emulua_restart(const char *argument);

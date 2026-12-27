// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// The program: LuaJIT, and the Lua files of the folder data/ that is beside it. It runs
// data/main.lua, that answers a table with
//   title, width, height   of the window
//   start(argument)        called once the window is there
//   frame()                called for each frame
//   stop()                 called at the end
//   fail(message)          called when one of the others raised an error; `frame` goes on after it
// and gives them to the loop of emucore.so. The Lua code reaches all the rest through the FFI.
// References: https://www.lua.org/manual/5.1/manual.html#3 and https://luajit.org/ext_c_api.html
#define _GNU_SOURCE
#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "lauxlib.h"
#include "lua.h"
#include "lualib.h"

#include "emu_core.h"
#include "emu_lua.h"

#define DATA_FOLDER "data"
#define MAIN_FILE "main.lua"
#define NAME_SIZE 512
#define PATH_SIZE 4096

// Every Lua state starts with these limits, above the defaults of LuaJIT, which are for small
// programs. The main thread asks for more in main.lua.
// https://luajit.org/running.html#opt_O
#define JIT_OPTIONS \
    "jit.opt.start('maxtrace=2000', 'maxrecord=8000', 'maxmcode=16384', 'sizemcode=128')"

struct emulua_thread {
    pthread_t id;
    char *path, *text;
    void *a, *b;
    char *error; // set once, before `has_error`
    int has_error;
};

// The headers, one after the other, for emulua_declarations.
// https://sourceware.org/binutils/docs/as/Incbin.html
extern const char DECLARATIONS[] __asm__("DECLARATIONS"); // as it is, with no _ before it
#ifdef __APPLE__
#define READ_ONLY ".section __TEXT,__const\n"
#else
#define READ_ONLY ".section .rodata\n"
#endif
__asm__(
    READ_ONLY
    "DECLARATIONS:\n"
    ".incbin \"native/emu_core.h\"\n"
    ".incbin \"native/emu_lua.h\"\n"
    ".byte 0\n"
    ".text\n");

static char data_folder[PATH_SIZE];
static lua_State *state; // of the main thread
static char *first_argument;
static char *restart_argument;

static void start_again(void);
static void find_data(void);
static bool load_program(emu_program *program);
static void start(void), frame(void), stop(void);
static void call(const char *name, int argument_count);
static void report_error(void);
static lua_State *new_state(void);
static int search(lua_State *L);
static bool has_file(const char *path);
static int load_file(lua_State *L, const char *path);
static int add_traceback(lua_State *L);
static void *run_thread(void *given);

int main(int argc, char **argv) {
    first_argument = argc > 1 ? argv[1] : NULL;
    find_data();
    state = new_state();
    emu_program program = { .start = start, .frame = frame, .stop = stop };
    if (!load_program(&program)) {
        return 1;
    }
    emu_run(&program); // on macOS it never returns: the system ends the program from there
    return 0; // without lua_close: the system takes the memory back faster than Lua would free it
}

const char *emulua_declarations(void) {
    return DECLARATIONS;
}

const char *emulua_data(void) {
    return data_folder;
}

emulua_thread *emulua_thread_start(const char *path, const char *text, void *a, void *b) {
    emulua_thread *thread = calloc(1, sizeof *thread);
    thread->path = strdup(path);
    thread->text = strdup(text);
    thread->a = a;
    thread->b = b;
    int problem = pthread_create(&thread->id, NULL, run_thread, thread);
    if (problem != 0) {
        thread->error = strdup(strerror(problem));
        thread->has_error = 1;
    }
    return thread;
}

const char *emulua_thread_error(emulua_thread *thread) {
    return __atomic_load_n(&thread->has_error, __ATOMIC_ACQUIRE) ? thread->error : NULL;
}

void emulua_thread_wait(emulua_thread *thread) {
    pthread_join(thread->id, NULL);
}

void emulua_restart(const char *argument) {
    if (!restart_argument) {
        atexit(start_again);
    }
    free(restart_argument);
    restart_argument = strdup(argument);
    emu_quit();
}

static void start_again(void) {
    fflush(NULL);
    emu_start_again(restart_argument);
}

// Beside the program, wherever it was started from.
static void find_data(void) {
    const char *program = emu_executable();
    const char *slash = strrchr(program, '/');
    int length = slash ? (int)(slash - program) : 0;
    snprintf(data_folder, sizeof data_folder, "%.*s/" DATA_FOLDER, length, program);
}

// Runs main.lua. The table it answers stays in the registry, where `call` finds its functions.
static bool load_program(emu_program *program) {
    lua_pushcfunction(state, add_traceback);
    if (load_file(state, MAIN_FILE) != 0 || lua_pcall(state, 0, 1, 1) != 0) {
        fprintf(stderr, "%s\n", lua_tostring(state, -1));
        return false;
    }
    int table = lua_gettop(state);
    lua_getfield(state, table, "title");
    program->title = lua_tostring(state, -1); // good while the table has it
    lua_getfield(state, table, "width");
    program->width = (int)lua_tointeger(state, -1);
    lua_getfield(state, table, "height");
    program->height = (int)lua_tointeger(state, -1);

    lua_settop(state, table);
    lua_setfield(state, LUA_REGISTRYINDEX, "program");
    lua_settop(state, 0);
    return true;
}

static void start(void) {
    if (first_argument) {
        lua_pushstring(state, first_argument);
    } else {
        lua_pushnil(state);
    }
    call("start", 1);
}

static void frame(void) {
    call("frame", 0);
}

static void stop(void) {
    call("stop", 0);
}

// Calls a function of the program. Its arguments are all that the stack has.
static void call(const char *name, int argument_count) {
    lua_getfield(state, LUA_REGISTRYINDEX, "program");
    lua_getfield(state, -1, name);
    lua_remove(state, -2);

    // below the arguments: first add_traceback, then the function
    lua_insert(state, 1);
    lua_pushcfunction(state, add_traceback);
    lua_insert(state, 1);

    if (lua_pcall(state, argument_count, 0, 1) != 0) {
        report_error();
    }
    lua_settop(state, 0);
}

// Gives the error on the top of the stack to `fail` of the program. When that fails too, there is
// nobody left to tell. The bottom of the stack is still add_traceback.
static void report_error(void) {
    lua_getfield(state, LUA_REGISTRYINDEX, "program");
    lua_getfield(state, -1, "fail");
    lua_pushvalue(state, -3);
    if (lua_pcall(state, 1, 0, 1) != 0) {
        fprintf(stderr, "%s\n", lua_tostring(state, -1));
        _exit(1);
    }
}

static lua_State *new_state(void) {
    lua_State *L = luaL_newstate();
    luaL_openlibs(L);
    if (luaL_dostring(L, JIT_OPTIONS) != 0) {
        fprintf(stderr, "%s\n", lua_tostring(L, -1)); // it runs without the compiler
    }

    // `require` looks in what is preloaded (its loader 1), then in data/, and nowhere else
    lua_getglobal(L, "package");
    lua_getfield(L, -1, "loaders");
    lua_pushcfunction(L, search);
    lua_rawseti(L, -2, 2);
    for (int i = (int)lua_objlen(L, -1); i > 2; i--) {
        lua_pushnil(L);
        lua_rawseti(L, -2, i);
    }
    lua_settop(L, 0);
    return L;
}

// A searcher of `require`: "swf.shape" is in swf/shape.lua, or else in swf/shape/init.lua.
// https://www.lua.org/manual/5.1/manual.html#pdf-package.loaders
static int search(lua_State *L) {
    const char *name = luaL_checkstring(L, 1);
    char base[NAME_SIZE - 16]; // leaves room in `path` for "/init.lua"
    char path[NAME_SIZE];
    snprintf(base, sizeof base, "%s", name);
    for (char *at = base; *at; at++) {
        if (*at == '.') {
            *at = '/';
        }
    }
    snprintf(path, sizeof path, "%s.lua", base);
    if (!has_file(path)) {
        snprintf(path, sizeof path, "%s/init.lua", base);
    }
    if (!has_file(path)) {
        lua_pushfstring(L, "\n\tno module '%s' in %s", name, data_folder);
        return 1;
    }
    if (load_file(L, path) != 0) {
        return lua_error(L);
    }
    return 1;
}

static bool has_file(const char *path) {
    char whole[PATH_SIZE + NAME_SIZE];
    snprintf(whole, sizeof whole, "%s/%s", data_folder, path);
    return access(whole, R_OK) == 0;
}

// Compiles a file of data/. Leaves its function on the stack, or the error when the answer is not
// 0. Errors name the file by its path inside data/.
static int load_file(lua_State *L, const char *path) {
    char whole[PATH_SIZE + NAME_SIZE];
    char chunk_name[NAME_SIZE + 1]; // the @ tells Lua that it is a file
    snprintf(whole, sizeof whole, "%s/%s", data_folder, path);
    snprintf(chunk_name, sizeof chunk_name, "@%s", path);

    FILE *file = fopen(whole, "rb");
    if (!file) {
        lua_pushfstring(L, "could not open %s", whole);
        return LUA_ERRFILE;
    }
    fseek(file, 0, SEEK_END);
    long size = ftell(file);
    rewind(file);
    char *text = malloc(size > 0 ? (size_t)size : 1);
    size_t count = size > 0 ? fread(text, 1, (size_t)size, file) : 0;
    fclose(file);

    int problem = luaL_loadbuffer(L, text, count, chunk_name);
    free(text);
    return problem;
}

static int add_traceback(lua_State *L) {
    const char *message = lua_tostring(L, 1);
    luaL_traceback(L, L, message ? message : "error that is not a text", 1);
    return 1;
}

static void *run_thread(void *given) {
    emulua_thread *thread = given;
    lua_State *L = new_state();
    lua_pushcfunction(L, add_traceback);
    int problem = load_file(L, thread->path);
    if (problem == 0) {
        lua_pushstring(L, thread->text);
        lua_pushlightuserdata(L, thread->a);
        lua_pushlightuserdata(L, thread->b);
        problem = lua_pcall(L, 3, 0, 1);
    }
    if (problem != 0) {
        const char *message = lua_tostring(L, -1);
        thread->error = strdup(message ? message : "unknown error");
        __atomic_store_n(&thread->has_error, 1, __ATOMIC_RELEASE);
    }
    lua_close(L);
    return NULL;
}

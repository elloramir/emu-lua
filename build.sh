#!/bin/sh
# Copyright 2026 Elloramir.
# SPDX-License-Identifier: AGPL-3.0-only

# Builds the player in native/bin:
#   emulua       the program, with LuaJIT inside: it runs data/main.lua (emulua.exe on Windows)
#   emucore.so   the window, the drawing, the sound and the network (emucore.dll on Windows)
#   data/        a copy of the Lua code
#   emu.ico      the icon of the window
#
#   ./build.sh                  builds
#   ./build.sh --run [address]  opens what was built, with the url or the path of a swf
#   ./build.sh --pack           builds, and leaves in native/dist a folder to give, and its .tar.gz
#
# It needs a C compiler and make, and on each system:
#   Linux     the headers of X11, Xi, Xcursor, EGL, OpenGL and PulseAudio
#   macOS     the command line tools of Xcode
#   Windows   MSYS2, in its UCRT64 terminal, with the packages of gcc and make
# All the rest is in native/libs.
set -e

CC=${CC:-cc}
WARNINGS="-Wall -Wextra -Wno-unused-function -Wno-unused-parameter -Wno-sign-compare
    -Wno-missing-field-initializers"
FLAGS="-std=gnu11 -O2 -DNDEBUG $WARNINGS"

MODULES="platform libs math jobs swf render avm player flash api plugins" # folders of Lua code

started_in=$(pwd)
cd "$(dirname "$0")"
bin=native/bin
dist=native/dist/emu-lua
luajit=native/libs/luajit

case $(uname -s) in
    Linux) system=linux program=emulua library=emucore.so ;;
    Darwin) system=mac program=emulua library=emucore.so ;;
    MINGW* | MSYS*) system=windows program=emulua.exe library=emucore.dll ;;
    *) echo "there is no version for $(uname -s)" >&2 && exit 1 ;;
esac

build() {
    mkdir -p $bin
    # the oldest macOS it runs on
    export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-11.0}"
    make -s -j4 -C $luajit/src amalg BUILDMODE=static CC="$CC" > /dev/null
    compile_$system

    cp emu.ico $bin
    copy_data $bin/data
}

# In the three, only the functions of our headers are seen from outside. Those of emu_lua.h have to
# be, for the FFI to find them in the program itself.

# shellcheck disable=SC2086
compile_linux() {
    # -flto=auto: it is one file, and this shares the work among the processors
    $CC $FLAGS -flto=auto -fPIC -shared -Wl,-soname,$library \
        -Wl,--version-script=native/emu_core.map -o $bin/$library native/emu_core.c \
        -lm -lpthread -ldl -lX11 -lXi -lXcursor -lEGL -lGL -lpulse-simple

    $CC $FLAGS -I$luajit/src -Wl,-E -Wl,-rpath,'$ORIGIN' \
        -o $bin/$program native/emu_lua.c $luajit/src/libluajit.a $bin/$library -lm -ldl -lpthread
}

# shellcheck disable=SC2086
compile_mac() {
    # Objective-C, for the window and the sound. Apple calls all of OpenGL deprecated.
    $CC $FLAGS -Wno-deprecated-declarations -flto -x objective-c -dynamiclib \
        -install_name @rpath/$library -Wl,-exported_symbol,'_emu_*' -o $bin/$library \
        native/emu_core.c -framework AppKit -framework QuartzCore -framework OpenGL \
        -framework AudioToolbox

    $CC $FLAGS -I$luajit/src -Wl,-rpath,@loader_path \
        -o $bin/$program native/emu_lua.c $luajit/src/libluajit.a $bin/$library
}

# -static: the libraries of the compiler go inside, and nothing has to be installed.
# shellcheck disable=SC2086
compile_windows() {
    names_of emu native/emu_core.h > $bin/emucore.def
    names_of emulua native/emu_lua.h > $bin/emulua.def

    $CC $FLAGS -Wno-unknown-pragmas -flto=auto -static -shared -o $bin/$library \
        native/emu_core.c $bin/emucore.def \
        -lws2_32 -lole32 -lgdi32 -lshell32 -lopengl32 -lwinmm -lpthread

    windres -I native native/emulua.rc $bin/emulua.o
    $CC $FLAGS -I$luajit/src -static -mwindows -o $bin/$program native/emu_lua.c $bin/emulua.o \
        $bin/emulua.def $luajit/src/libluajit.a $bin/$library -lpthread
    rm $bin/emucore.def $bin/emulua.def $bin/emulua.o
}

# The functions of a header that begin with a prefix, as a .def: what a program of Windows shows.
names_of() {
    echo EXPORTS
    grep -v '^//' "$2" | grep -o "\b$1_[a-z_]*(" | tr -d '(' | sort -u
}

# Only the Lua code, and the font that it reads. What the player wrote there stays, and so do the
# plugins that somebody put in it.
copy_data() {
    mkdir -p "$1"
    for module in $MODULES; do
        [ "$module" = plugins ] || rm -rf "${1:?}/$module"
    done
    # shellcheck disable=SC2086
    find main.lua $MODULES -type f \( -name '*.lua' -o -name '*.ttf' \) | tar -cf - -T - |
        tar -xf - -C "$1"
}

pack() {
    rm -rf $dist
    mkdir -p $dist/licenses
    cp $bin/$program $bin/$library $bin/emu.ico LICENSE $dist
    strip -x $dist/$program $dist/$library # -x: what the FFI looks for stays

    copy_data $dist/data
    # the plugins that git ignores are private: they stay with the person who builds
    for plugin in plugins/*/; do
        if git check-ignore -q "$plugin" 2> /dev/null; then
            rm -rf "$dist/data/$plugin"
        fi
    done

    cp $luajit/COPYRIGHT $dist/licenses/luajit.txt
    cp native/libs/sokol/LICENSE $dist/licenses/sokol.txt
    cp native/libs/stb/LICENSE $dist/licenses/stb.txt
    cp native/libs/libdeflate/COPYING $dist/licenses/libdeflate.txt
    cp native/libs/lz4-LICENSE $dist/licenses/lz4.txt

    tar -C native/dist -czf "$dist-$system-$(uname -m).tar.gz" emu-lua
    echo "packed in $dist"
}

case ${1:-} in
    '')
        build
        ;;
    --run)
        shift
        built=$(pwd)/$bin/$program
        [ -x "$built" ] || { echo "build it first, with ./build.sh" >&2; exit 1; }
        cd "$started_in" # the address can be a path from there
        exec "$built" "$@"
        ;;
    --pack)
        build
        pack
        ;;
    *)
        echo "unknown option: $1" >&2
        exit 1
        ;;
esac

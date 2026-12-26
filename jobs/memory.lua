-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- How the memory of the program is given back: the pace of the garbage collector of the main
-- thread, and what the C library keeps of what was freed.
-- References: https://www.lua.org/manual/5.1/manual.html#2.10 and
-- https://man7.org/linux/man-pages/man3/mallopt.3.html
Memory = {}

-- By default a collection only starts when there is twice of what the last one left, and works
-- twice as fast as memory is asked for. With hundreds of MB alive that is as much garbage. Starting
-- soon and going fast costs the same: there are fewer steps, and each one does more.
local PAUSE = 110 -- percent
local STEP = 600 -- percent

-- Bytes from which a block is asked for, and given back, to the system by itself. The library
-- raises it as it sees bigger blocks freed, up to 32 MB, and then they leave holes that stay.
local OWN_BLOCK = 256 * 1024
-- Heaps for the threads to not wait for each other. By default there are eight for each core, and
-- each one keeps its own holes.
local MAX_HEAPS = 2

-- Seconds between two times that the holes are given back. They grow to more than 100 MB in some
-- minutes of play, and it takes a frame of 10 to 20 ms.
local TRIM_SECONDS = 120

-- parameters of mallopt
local MMAP_THRESHOLD, TRIM_THRESHOLD, ARENA_MAX = -3, -1, -8

local isGlibc = false
local lastTrim = 0

local setLibrary

function Memory.start()
    collectgarbage("setpause", PAUSE)
    collectgarbage("setstepmul", STEP)
    isGlibc = ffi.os == "Linux" and pcall(setLibrary)
    lastTrim = love.timer.getTime()
end

-- Once a frame.
function Memory.update()
    local now = love.timer.getTime()
    if isGlibc and now - lastTrim > TRIM_SECONDS then
        lastTrim = now
        ffi.C.malloc_trim(0)
    end
end

-- Fails where the C library is another one.
function setLibrary()
    ffi.cdef([[
        int mallopt(int param, int value);
        int malloc_trim(size_t pad);
    ]])
    ffi.C.mallopt(MMAP_THRESHOLD, OWN_BLOCK)
    ffi.C.mallopt(TRIM_THRESHOLD, OWN_BLOCK)
    ffi.C.mallopt(ARENA_MAX, MAX_HEAPS)
end

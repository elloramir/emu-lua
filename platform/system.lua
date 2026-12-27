-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The clock, and what is asked of the machine and of the desktop.
System = {}

-- Seconds since an unknown moment: only the difference of two says something.
function System.time()
    return Native.emu_time()
end

-- Seconds since 1970, with their fraction.
function System.wallTime()
    return Native.emu_wall_time()
end

function System.sleep(seconds)
    Native.emu_sleep(seconds)
end

function System.coreCount()
    return Native.emu_core_count()
end

-- In the browser, or in the program that the desktop has for it. Answers whether it was asked.
function System.openUrl(address)
    return Native.emu_open_url(address) ~= 0
end

function System.clipboard()
    return ffi.string(Native.emu_clipboard())
end

function System.setClipboard(text)
    Native.emu_set_clipboard(text)
end

-- Ends the program after this frame.
function System.quit()
    Native.emu_quit()
end

-- Ends it, and starts it again with another address in the command line.
function System.restart(address)
    ffi.C.emulua_restart(address)
end

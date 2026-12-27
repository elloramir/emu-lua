-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The files of the program, that are all in data/, beside it: its code, and what it writes. A path
-- goes from there.
Files = {}

local FILE = ("f"):byte()

local FOLDER = ffi.string(ffi.C.emulua_data())

local pathOf, write

-- The whole path of data/, without a / at the end.
function Files.folder()
    return FOLDER
end

-- The folder the program was started in.
function Files.current()
    return ffi.string(Native.emu_working_directory())
end

-- All of a file, nil when there is none.
function Files.read(path)
    local file = io.open(pathOf(path), "rb")
    if not file then
        return nil
    end
    local text = file:read("*a") -- nil for a folder
    file:close()
    return text
end

-- Answers whether it was written.
function Files.write(path, text)
    return write(path, text, "wb")
end

function Files.append(path, text)
    return write(path, text, "ab")
end

function Files.remove(path)
    return Native.emu_remove(pathOf(path)) ~= 0
end

-- Makes the ones above it too.
function Files.makeFolder(path)
    return Native.emu_make_folder(pathOf(path)) ~= 0
end

-- { size, modified } of a file: the first in bytes, and the second in seconds since 1970. Nil when
-- it is no file.
function Files.info(path)
    local info = Native.emu_file_info_of(pathOf(path))
    if info.kind ~= FILE then
        return nil
    end
    return { size = info.size, modified = info.modified }
end

-- The names of what is in a folder, in no order. None when there is no such folder.
function Files.list(path)
    local names = {}
    local opened = Native.emu_folder_open(pathOf(path))
    if opened == nil then
        return names
    end
    local found = Native.emu_folder_next(opened)
    while found ~= nil do
        names[#names + 1] = ffi.string(found)
        found = Native.emu_folder_next(opened)
    end
    Native.emu_folder_close(opened)
    return names
end

-- The function of a file of Lua. Nil and why when it can not be read.
function Files.load(path)
    local text = Files.read(path)
    if not text then
        return nil, "there is no file " .. path
    end
    return loadstring(text, "@" .. path)
end

function pathOf(path)
    return FOLDER .. "/" .. path
end

function write(path, text, mode)
    local file = io.open(pathOf(path), mode)
    if not file then
        return false
    end
    local isWritten = file:write(text)
    file:close()
    return isWritten ~= nil
end

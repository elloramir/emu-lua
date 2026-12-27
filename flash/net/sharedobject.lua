-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.net.SharedObject: what scripts keep between runs, by name. It is written when a script
-- flushes it and when the program ends, as plain text: what a movie keeps there, a password it was
-- asked to remember included, can be read by who reads the save directory.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/net/SharedObject.html
SharedObject = {}

local rawget, rawset = rawget, rawset
local NULL = AVMValues.NULL

local FOLDER = "shared/" -- in the save directory, one JSON file for each

local opened = {} -- name -> object: who asks for a name again gets the same one

local methods, getters, statics = {}, {}, {}

local read, write, pathOf

function SharedObject.flushAll()
    for _, object in pairs(opened) do
        write(object)
    end
end

function statics.getLocal(class, name)
    if not opened[name] then
        local object = AVMClass.construct(class)
        rawset(object, "__name", name)
        object.data = read(name)
        opened[name] = object
    end
    return opened[name]
end

function methods.flush(this)
    write(this)
    return "flushed"
end

function methods.clear(this)
    this.data = AVMClass.construct(AVMNatives.Object)
end

function methods.setProperty(this, name, value)
    this.data[name] = value
end

-- These two are for the objects shared through a server, which there are none of.
function methods.close()
end

function methods.setDirty()
end

-- The bytes that are kept: none while there is nothing in `data`, which movies test to know whether
-- something was saved.
function getters.size(this)
    local written = AVMJson.stringify(this.data)
    if written == "{}" then
        return 0
    end
    return #written
end

-- An empty object when nothing was kept, or when what was kept can not be read.
function read(name)
    local kept = love.filesystem.read(pathOf(name))
    local ok, data = pcall(AVMJson.parse, kept or "{}")
    if not ok or not data or data == NULL then
        return AVMClass.construct(AVMNatives.Object)
    end
    return data
end

function write(object)
    local name = rawget(object, "__name")
    local ok, text = pcall(AVMJson.stringify, object.data)
    if not ok then
        Report.note("a SharedObject could not be kept: " .. name)
        return
    end

    -- a script that only looked at one leaves no file behind
    local path = pathOf(name)
    if text ~= "{}" or love.filesystem.getInfo(path) then
        love.filesystem.createDirectory(FOLDER)
        love.filesystem.write(path, text)
    end
end

-- "shared/game_example_com_settings.json": each site has its own.
function pathOf(name)
    local site = Http.base and Http.base:match("^%a+://([^/]+)") or "local"
    local file = (site .. "_" .. name):gsub("[^%w_%-]", "_")
    return FOLDER .. file .. ".json"
end

Bridge.SharedObject = {
    slots = { data = { "object", NULL }, objectEncoding = { "uint", 3 } },
    methods = methods,
    getters = getters,
    statics = statics,
}

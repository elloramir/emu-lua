-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.net.URLVariables: an object written as "name=ellora&level=3", the way the forms of a page
-- are sent.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/net/URLVariables.html
-- https://url.spec.whatwg.org/#application/x-www-form-urlencoded
local NULL = AVMValues.NULL
local text = AVMValues.text

local methods = {}

local init, isList, pairText, unescaped

-- Adds what `source` has to what is there. A name that comes twice keeps its last value.
function methods.decode(this, source)
    for pair in text(source):gmatch("[^&]+") do
        local name, value = pair:match("^([^=]*)=(.*)$")
        if name then
            this[unescaped(name)] = unescaped(value)
        end
    end
end

-- In alphabetical order, so that the same variables always give the same text.
function methods.toString(this)
    local parts = {}
    local target, position, isThere = AVMRuntime.nextItem(this, 0)
    while isThere do
        local name, value = AVMRuntime.itemName(position), AVMRuntime.itemValue(target, position)
        if isList(value) then
            -- a list is the same name many times
            for i = 0, value.length - 1 do
                parts[#parts + 1] = pairText(name, value[i])
            end
        else
            parts[#parts + 1] = pairText(name, value)
        end
        target, position, isThere = AVMRuntime.nextItem(target, position)
    end
    table.sort(parts)
    return table.concat(parts, "&")
end

function isList(value)
    return type(value) == "table" and value ~= NULL and getmetatable(value).isArray
end

function pairText(name, value)
    local escape = AVMNatives.package("").encodeURIComponent
    return escape(nil, text(name)) .. "=" .. escape(nil, text(value))
end

-- A space can come as "+" or as "%20", and a real plus only as "%2B": the order matters.
function unescaped(value)
    local spaced = value:gsub("%+", " ")
    return AVMNatives.package("").unescape(nil, spaced)
end

function init(this, source)
    if source ~= nil and source ~= NULL then
        methods.decode(this, source)
    end
end

Bridge.URLVariables = {
    init = init,
    methods = methods,
}

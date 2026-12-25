-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The functions of the package flash.utils: the time, text, and the ones that look at classes:
-- from a name to the class, from a value to the name of its class, and describeType, which tells
-- its members in XML.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/utils/package.html
local NULL = AVMValues.NULL

local INT_LIMIT = 2 ^ 31

local addTimeout, onTimeout
local traitsOfValue, describe, memberTag, accessOf, sortedNames

-- Milliseconds since the player started.
function Bridge.getTimer()
    return Clock.now()
end

-- The two answer the number that clearTimeout and clearInterval take. What comes after the delay
-- is given to the function.
function Bridge.setTimeout(_, fn, delay, ...)
    return addTimeout(fn, delay, false, ...)
end

function Bridge.setInterval(_, fn, delay, ...)
    return addTimeout(fn, delay, true, ...)
end

function Bridge.clearTimeout(_, number)
    Clock.cancel(number)
end

Bridge.clearInterval = Bridge.clearTimeout

function Bridge.escapeMultiByte(_, text)
    return AVMNatives.package("").escape(nil, text)
end

function Bridge.unescapeMultiByte(_, text)
    return AVMNatives.package("").unescape(nil, text)
end

-- `name` is "flash.display.Sprite" or "flash.display::Sprite", as the code that asks sees it.
function Bridge.getDefinitionByName(_, name)
    local domain = AVMCompiler.callingDomain() or Player.domain
    return ApplicationDomain.definition(domain, AVMValues.text(name))
end

function Bridge.getQualifiedClassName(_, value)
    local traits = traitsOfValue(value)
    return traits and AVMClass.qualifiedName(traits) or "null"
end

function Bridge.getQualifiedSuperclassName(_, value)
    local traits = traitsOfValue(value)
    if not traits or not traits.super then
        return NULL
    end
    return AVMClass.qualifiedName(traits.super)
end

function Bridge.describeType(_, value)
    return AVMClass.construct(AVMNatives.package("").XML, describe(value))
end

function addTimeout(fn, delay, isRepeated, ...)
    -- the count is kept because there can be a nil among the arguments
    local call = { fn = fn, count = select("#", ...), ... }
    return Clock.after(AVMValues.number(delay or 0), isRepeated, onTimeout, call)
end

function onTimeout(call)
    local fn = call.fn
    AVMRuntime.run(fn.__fn, fn.__this or NULL, unpack(call, 1, call.count))
end

-- The traits of an object or, for a class, those of its objects; nil for null.
function traitsOfValue(value)
    if value == nil or value == NULL then
        return nil
    end
    if type(value) == "string" then
        return AVMClass.traitsOf(AVMNatives.String)
    end
    if type(value) == "number" then
        local isInt = value == math.floor(value) and math.abs(value) < INT_LIMIT
        return AVMClass.traitsOf(isInt and AVMNatives.int or AVMNatives.Number)
    end
    local traits = getmetatable(value)
    return traits.instance or traits
end

-- The text of the XML, as far as names, constants and members go:
--   <type name="game::Hero" base="flash.display::Sprite" isDynamic="false" ...>
--     <accessor name="alpha" access="readwrite" type="*"/><method name="jump"/>...
--   </type>
function describe(value)
    local traits = traitsOfValue(value)
    if not traits then
        return '<type name="null"/>'
    end

    -- of a class, the members are the static ones
    local isClass = AVMClass.isClass(value)
    local members = isClass and getmetatable(value) or traits
    local base = ""
    if isClass then
        base = "Class"
    elseif traits.super then
        base = AVMClass.qualifiedName(traits.super)
    end

    local head = '<type name="%s" base="%s" isDynamic="%s" isFinal="false" isStatic="%s">'
    local parts = {
        head:format(AVMClass.qualifiedName(traits), base, tostring(not traits.isSealed),
            tostring(isClass)),
    }
    for _, name in ipairs(sortedNames(members.kinds)) do
        parts[#parts + 1] = memberTag(members, name, isClass)
    end
    parts[#parts + 1] = "</type>"
    return table.concat(parts)
end

function memberTag(members, name, isClass)
    local kind = members.kinds[name]
    if kind == "slot" then
        local type = members.slotTypes[name]
        return ('<%s name="%s" type="%s"/>'):format(isClass and "constant" or "variable", name,
            type and type.name or "*")
    elseif kind == "method" then
        return ('<method name="%s"/>'):format(name)
    end
    return ('<accessor name="%s" access="%s" type="*"/>'):format(name, accessOf(members, name))
end

function accessOf(members, name)
    if not members.setters[name] then
        return "readonly"
    elseif not members.getters[name] then
        return "writeonly"
    end
    return "readwrite"
end

function sortedNames(kinds)
    local names = {}
    for name in pairs(kinds) do
        names[#names + 1] = name
    end
    table.sort(names)
    return names
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.system.ApplicationDomain, as the machine sees it: what the scripts of the files loaded in
-- it define, by qualified name. A domain has a parent, whose definitions come first; the ones of
-- the player are in the root of all of them.
--
-- A script runs the first time something it defines is asked for: that is what makes its classes.
-- Reference:
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/system/ApplicationDomain.html
AVMDomain = Object:extend()

local rawget = rawget

local serial = 0 -- of the last domain made

local holderIn, madeIn, runScript, keyOf

function AVMDomain:new(parent)
    serial = serial + 1
    self.serial = serial
    self.parent = parent
    self.scripts = {} -- "package::name" -> script

    -- Kept for player/movie.lua: name of a class -> the character it shows. In a table of its own,
    -- weak by domain, it would never be freed: what it holds refers back to the domain.
    self.symbols = {}

    self.holders = {} -- multiname -> the global object that has it: found once, it stays
end

-- Adds what a bytecode file (an Abc.read result) defines. Definitions already here stay.
function AVMDomain:add(data)
    for i, source in ipairs(data.scripts) do
        local script = { domain = self, data = data, index = i, global = nil, state = "new" }
        for _, trait in ipairs(source.traits) do
            local key = keyOf(trait.space.uri, trait.name)
            if not self.scripts[key] then
                self.scripts[key] = script
            end
        end
        source.made = script
    end
end

-- The code outside any class of the last script of a file, that runs when it is loaded.
function AVMDomain:start(data)
    local last = data.scripts[#data.scripts]
    if last then
        runScript(last.made)
    end
end

-- The global object that has the definition of a multiname, or nil.
function AVMDomain:holder(multiname)
    local holder = self.holders[multiname]
    if holder then
        return holder
    end
    for _, space in ipairs(multiname.spaces or {}) do
        holder = holderIn(self, space.uri, multiname.name)
        if holder then
            self.holders[multiname] = holder
            return holder
        end
    end
    return nil
end

-- The value of a definition by its multiname, nil when there is none.
function AVMDomain:value(multiname)
    if multiname.params then
        return AVMVector.classOf(self, multiname.params[1])
    end
    local holder = self:holder(multiname)
    if not holder then
        return nil
    end
    return holder[multiname.name]
end

-- The class a multiname is of, when it is already made; nil otherwise. For the compiler: it runs
-- nothing.
function AVMDomain:known(multiname)
    if multiname.params or not multiname.spaces then
        return nil
    end
    local domain = self
    while domain do
        for _, space in ipairs(multiname.spaces) do
            local class = madeIn(domain, space.uri, multiname.name)
            if class then
                return class
            end
        end
        domain = domain.parent
    end
    return nil
end

-- The value of a definition by its full name, "flash.display.Sprite" or "flash.display::Sprite",
-- nil when there is none. As in AVMDomain:value, its script runs if it did not yet.
function AVMDomain:named(fullName)
    local uri, name = fullName:match("^(.*)::([^:]+)$")
    if not uri then
        uri, name = fullName:match("^(.*)%.([^%.]+)$")
    end
    uri, name = uri or "", name or fullName
    local holder = holderIn(self, uri, name)
    return holder and holder[name]
end

-- The global object that has a definition, in the domain or above it. Runs its script.
function holderIn(domain, uri, name)
    -- the parents first
    if domain.parent then
        local holder = holderIn(domain.parent, uri, name)
        if holder then
            return holder
        end
    else
        local package = AVMNatives.packages[uri]
        if package and rawget(package, name) ~= nil then
            return package
        end
    end

    local script = domain.scripts[keyOf(uri, name)]
    if not script then
        return nil
    end
    runScript(script)
    return script.global
end

-- The class `name` of the domain itself, nil when its script did not finish yet.
function madeIn(domain, uri, name)
    local holder = not domain.parent and AVMNatives.packages[uri]
    if not holder then
        local script = domain.scripts[keyOf(uri, name)]
        holder = script and script.state == "done" and script.global
    end
    local value = holder and rawget(holder, name)
    if type(value) == "table" and getmetatable(value).instance then
        return value
    end
    return nil
end

function runScript(script)
    if script.state ~= "new" then
        return
    end
    script.state = "running"

    local data, domain = script.data, script.domain
    local source = data.scripts[script.index]
    local scope = {}
    local traits = AVMClass.fromTraits("global", source.traits, domain, data, scope)
    local global = AVMClass.allocate(traits)
    scope[1] = global -- its functions see it
    script.global = global

    local init = AVMRuntime.methodOf(domain, data, source.init, traits, {}, "script")
    init(global)
    script.state = "done"
end

function keyOf(uri, name)
    if uri == "" then
        return name
    end
    return uri .. "::" .. name
end

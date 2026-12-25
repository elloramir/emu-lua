-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.system.ApplicationDomain, the object a script knows an AVMDomain by. The domain is in
-- `__domain`, and the object in the `object` of the domain.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/system/ApplicationDomain.html
ApplicationDomain = {}

local rawget, rawset = rawget, rawset
local NULL = AVMValues.NULL

local system = AVMNatives.package("flash.system")

local MIN_DOMAIN_MEMORY = 1024 -- bytes

local methods, getters, staticGetters = {}, {}, {}

local init

-- The object of `domain`, always the same one.
function ApplicationDomain.of(domain)
    local object = domain.object
    if not object then
        -- not with the constructor: it would make another domain
        object = AVMClass.allocate(AVMClass.traitsOf(system.ApplicationDomain))
        rawset(object, "__domain", domain)
        domain.object = object
    end
    return object
end

-- What `domain` has with this name, as "flash.display.Sprite" or "flash.display::Sprite". It is an
-- error to ask for what is not there.
function ApplicationDomain.definition(domain, name)
    local value = domain:named(name)
    if value == nil then
        AVMRuntime.throw("ReferenceError", 1065, "Variable " .. AVMValues.text(name)
            .. " is not defined.")
    end
    return value
end

function getters.parentDomain(this)
    local parent = rawget(this, "__domain").parent
    return parent and ApplicationDomain.of(parent) or NULL
end

function methods.hasDefinition(this, name)
    return rawget(this, "__domain"):named(name) ~= nil
end

function methods.getDefinition(this, name)
    return ApplicationDomain.definition(rawget(this, "__domain"), name)
end

function methods.getQualifiedDefinitionNames(this)
    local names = {}
    for name in pairs(rawget(this, "__domain").scripts) do
        names[#names + 1] = name
    end
    table.sort(names)
    return AVMArray.of(names, #names)
end

-- The domain of the code that asks.
function staticGetters.currentDomain()
    return ApplicationDomain.of(AVMCompiler.callingDomain() or Player.domain)
end

function staticGetters.MIN_DOMAIN_MEMORY_LENGTH()
    return MIN_DOMAIN_MEMORY
end

-- A new domain, under `parent` or under the classes of the player.
function init(this, parent)
    local above = Player.systemDomain
    if parent ~= nil and parent ~= NULL then
        above = rawget(parent, "__domain")
    end
    rawset(this, "__domain", AVMDomain(above))
end

Bridge.ApplicationDomain = {
    init = init,
    methods = methods,
    getters = getters,
    staticGetters = staticGetters,
}

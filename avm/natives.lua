-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Where the classes and functions that are written in Lua are kept, by package and name: the ones
-- of the language (avm/classes/) and the ones of the player (flash/).
--
--   AVMNatives.define({ name = "Sprite", uri = "flash.display", methods = methods, ... })
--   AVMNatives.package("flash.display").Sprite
--
-- See AVMClass.define for what a class can have. A function in a package is a plain Lua
-- function(this, ...): `this` is the package, and means nothing.
--
-- Four classes of the language are fields too, set by the files that define them:
-- AVMNatives.Object, which the others extend, and String, Number and int, for the class of a value
-- that is no object.
AVMNatives = {}

AVMNatives.packages = { [""] = {} } -- "flash.display" -> { Sprite = class... }

local classMethods, classGetters = {}, {}

-- Makes a class with AVMClass.define, puts it where scripts find it, and answers it.
function AVMNatives.define(spec)
    local class = AVMClass.define(spec)
    local traits = AVMClass.traitsOf(class)
    AVMNatives.package(traits.uri)[traits.name] = class
    return class
end

-- The table of a package, made when nothing was in it yet.
function AVMNatives.package(uri)
    local package = AVMNatives.packages[uri]
    if not package then
        package = {}
        AVMNatives.packages[uri] = package
    end
    return package
end

function classMethods.toString(class)
    return "[class " .. getmetatable(class).instance.name .. "]"
end

function classMethods.hasOwnProperty(class, name)
    return AVMRuntime.hasProperty(class, name)
end

function classGetters.prototype(class)
    return rawget(class, "__prototype")
end

-- What every class object answers to. AVMClass puts them in, but not in its `kinds`: they are not
-- static members of the class.
AVMNatives.ClassMembers = { methods = classMethods, getters = classGetters }

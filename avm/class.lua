-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The classes of ActionScript. What the objects of a class have is a table of traits, and that
-- table is the metatable of every object of the class:
--   name, uri      "Sprite", "flash.display"
--   class          the class object (what the name of the class gives to a script)
--   super          the traits of the class above, nil for Object
--   kinds          name -> "slot", "method", "getter" or "setter", those of `super` included
--   methods        name -> function(this, ...), those of `super` included
--   getters        name -> function(this), and setters: name -> function(this, value)
--   coerce         name of a slot with a type -> what converts a value to it
--   slotTypes      name of a slot -> the multiname of its type
--   slotNames      number of a slot -> its name
--   defaults       name -> what a slot starts as
--   ancestors      traits -> true, for itself, the ones above and the interfaces of all of them
--   init           function(this, ...): its constructor
--   allocate       function(this, traits), run before any constructor, for the classes of the
--                  player that keep something of their own in the object
--   make           function(...) -> value, instead of the two above, for `new` of a class whose
--                  objects are not plain tables of fields (not inherited)
--   fallback       function(this, name) for a name that nothing above answers. A slot that starts
--                  null is then left out of the object, for it to answer too
--   getAt, setAt   function(this, index[, value]) for object[number], of a class with one
--   accepts        function(value) -> whether a value that has not these traits is of the class all
--                  the same: 3 is an int (not inherited)
--   isSealed       new properties should be an error. Nothing checks it: only describeType tells it
--   newNode, kindOfNode   of the classes of the display list, see player/script.lua
--   domain, scope  of the classes of a file: its AVMDomain, and the scope chain its methods see
--   convert, itemDefault  of Vector.<T>, see avm/classes/vector.lua
-- and the marks of the special ones, see MARKS.
--
-- A class object has a metatable of the same form with what is static, plus `instance`: the traits
-- of its objects.
--
-- AVMClass.define makes the classes written in Lua, and AVMClass.fromBytecode the ones of a file.
-- The flattened tables cost a few microseconds a class, and save going up the chain on every use.
--
-- Reference: AVM2 Overview (Adobe), chapter 4: "Instance", "Trait" and "Class"; and Ruffle's
-- https://github.com/ruffle-rs/ruffle/blob/master/core/src/avm2/class.rs
AVMClass = {}

local rawget, rawset, type = rawget, rawset, type

local NULL = AVMValues.NULL

-- What tells apart the objects that the machine treats in a way of their own.
local MARKS = { "isArray", "isDictionary", "isFunction", "isXML", "isDate" }

-- The tables a class starts with a copy of, from the class above it.
local INHERITED_TABLES = {
    "kinds", "methods", "getters", "setters", "coerce", "defaults", "slotTypes", "slotNames",
    "ancestors",
}

-- The single fields a class has from the one above, unless it brings its own. The marks are too.
local INHERITED_FIELDS = {
    "init", "allocate", "fallback", "getAt", "setAt", "newNode", "kindOfNode",
}

-- What AVMClass.define takes: a name that is not here is a mistake.
local SPEC_FIELDS = {
    name = true, uri = true, super = true, make = true, call = true, isSealed = true,
    accepts = true, methods = true, getters = true, setters = true, slots = true, statics = true,
    staticGetters = true, staticSetters = true, interfaces = true,
}
for _, mark in ipairs(MARKS) do
    INHERITED_FIELDS[#INHERITED_FIELDS + 1] = mark
end
for _, field in ipairs(INHERITED_FIELDS) do
    SPEC_FIELDS[field] = true
end

-- Name of a type of the language -> what converts a value to it. Any other type is a class.
local CONVERTERS = {
    int     = AVMValues.int,
    uint    = AVMValues.uint,
    Number  = AVMValues.number,
    Boolean = AVMValues.truthy,
    String  = AVMValues.coerceText,
    object  = AVMValues.coerceObject,
}

-- Name of a type -> what a variable of it starts as; null for the other types.
local DEFAULTS = {
    int     = 0,
    uint    = 0,
    Number  = 0 / 0,
    Boolean = false,
}

-- A compiled method, and the step that stood for it until it was compiled -> a table that is the
-- same for both: a method taken as a value has to be the same one before and after, or a listener
-- could not be removed. Not one -> the other: the step reaches the compiled method, and in LuaJIT a
-- value that reaches its own weak key keeps both alive, with the domain and the file they are of.
AVMClass.lazyOf = setmetatable({}, { __mode = "k" })

-- For api/patches.lua, that changes methods: the traits of the classes of files, as keys, and
-- what to call with each new one before anything uses it.
AVMClass.made = setmetatable({}, { __mode = "k" })
AVMClass.onMade = nil

local newTraits, copyInto, addMembers, addSlots, addStatics, addInterface
local addTrait, addSlotTrait, slotDefault, lazyMethod
local newClassObject, callable, newPrototype, finish, indexOf, newIndexOf

-- The class of the player `spec.name` in the package `spec.uri`:
--   super        the class object above (Object by default, false for none)
--   init         constructor; without one, that of the class above
--   allocate, make, fallback, accepts, getAt, setAt, isSealed, newNode, kindOfNode and the marks:
--                see above
--   methods, getters, setters        of its objects
--   slots        name -> { type, default }: plain fields, `type` as in CONVERTERS or nil
--   statics      name -> value; a Lua function is a static method(class, ...)
--   staticGetters, staticSetters
--   call         function(class, value) when the class is called as a function
--   interfaces   list of class objects
function AVMClass.define(spec)
    for field in pairs(spec) do
        assert(SPEC_FIELDS[field], "unknown field in the class " .. spec.name)
    end
    local superClass = spec.super
    if superClass == nil then
        superClass = AVMNatives.Object
    end
    local super = superClass and getmetatable(superClass).instance or nil

    -- what its objects have
    local traits = newTraits(spec.name, spec.uri or "", super)
    for _, field in ipairs(INHERITED_FIELDS) do
        traits[field] = spec[field] or traits[field]
    end
    traits.isSealed = spec.isSealed or false
    traits.make = spec.make
    traits.accepts = spec.accepts
    addMembers(traits, spec.methods, spec.getters, spec.setters)
    addSlots(traits, spec.slots or {})
    for _, interface in ipairs(spec.interfaces or {}) do
        addInterface(traits, interface)
    end

    -- what the class itself has
    local class, static = newClassObject(traits, spec.call)
    addStatics(class, static, spec.statics or {})
    addMembers(static, nil, spec.staticGetters, spec.staticSetters)

    finish(traits)
    finish(static)
    return class
end

-- The class number `index` of `data` (an Abc.read result) under `superClass` (nil for an
-- interface). `scope` is the scope chain of the script where it is made, and its methods get it
-- with the class itself at the end. Its static constructor is left for the caller to run.
function AVMClass.fromBytecode(domain, data, index, superClass, scope)
    local instance, statics = data.instances[index], data.classes[index]
    local super = superClass and getmetatable(superClass).instance or nil
    local traits = newTraits(instance.name.name, instance.name.spaces[1].uri, super)
    traits.isSealed = instance.isSealed
    traits.domain = domain

    -- the scope chain its methods see
    local class, static = newClassObject(traits)
    local chain = {}
    for i = 1, #scope do
        chain[i] = scope[i]
    end
    chain[#chain + 1] = class
    traits.scope = chain

    for _, trait in ipairs(instance.traits) do
        addTrait(traits, trait, domain, data, chain)
    end
    for _, trait in ipairs(statics.traits) do
        addTrait(static, trait, domain, data, chain)
        if static.defaults[trait.name] ~= nil then
            rawset(class, trait.name, static.defaults[trait.name])
        end
    end
    traits.init = AVMRuntime.methodOf(domain, data, instance.iinit, traits, chain, traits.name)

    for _, multiname in ipairs(instance.interfaces) do
        local interface = domain:value(multiname)
        if interface and interface ~= NULL then
            addInterface(traits, interface)
        end
    end
    finish(traits)
    finish(static)
    AVMClass.made[traits] = true
    if AVMClass.onMade then
        AVMClass.onMade(traits)
    end
    return class
end

-- A table of traits for the objects that are not of a class: the ones that hold the variables of a
-- method, and the globals of a script.
function AVMClass.fromTraits(name, list, domain, data, scope)
    local traits = newTraits(name, "", nil)
    for _, trait in ipairs(list) do
        addTrait(traits, trait, domain, data, scope)
    end
    finish(traits)
    return traits
end

-- A new object of `traits`, before any constructor.
function AVMClass.allocate(traits)
    local object = {}
    local hasFallback = traits.fallback ~= nil
    for name, value in pairs(traits.defaults) do
        if value ~= NULL or not hasFallback then
            object[name] = value
        end
    end
    setmetatable(object, traits)
    if traits.allocate then
        traits.allocate(object, traits)
    end
    return object
end

-- What a script gets with `new`.
function AVMClass.construct(class, ...)
    local static = getmetatable(class)
    local traits = static and static.instance
    if not traits then
        AVMRuntime.throw("TypeError", 1007, "Instantiation attempted on a non-constructor.")
    end
    if traits.make then
        return traits.make(...)
    end
    local object = AVMClass.allocate(traits)
    traits.init(object, ...)
    return object
end

-- Whether `value` is a class object: only their metatables have the traits of their instances.
function AVMClass.isClass(value)
    return type(value) == "table" and getmetatable(value).instance ~= nil
end

-- The traits of the objects of a class object; nil for what is not one.
function AVMClass.traitsOf(class)
    local static = getmetatable(class)
    return static and static.instance
end

-- Whether `value` is of the class whose traits are `traits`.
function AVMClass.is(value, traits)
    if value == nil or value == NULL then
        return false
    end
    local own = getmetatable(value)
    if own and own.ancestors and own.ancestors[traits] then
        return true
    end
    if traits.accepts then
        return traits.accepts(value)
    end
    return false
end

-- "flash.display::Sprite"
function AVMClass.qualifiedName(traits)
    if traits.uri == "" then
        return traits.name
    end
    return traits.uri .. "::" .. traits.name
end

-- Whether the type of a file is `*`, that takes any value as it is. No type at all is the same.
function AVMClass.isAnyType(multiname)
    return not multiname or multiname.name == "*" or multiname.name == ""
end

-- What converts to a type of a file, nil for `*`.
function AVMClass.coercionOf(multiname)
    if AVMClass.isAnyType(multiname) then
        return nil
    end
    return AVMClass.converterTo(multiname.name)
end

-- What converts to a type, by its name: "int", "String" or that of any class.
function AVMClass.converterTo(typeName)
    return CONVERTERS[typeName] or AVMValues.coerceObject
end

-- What a variable of a type starts as, by the name of the type.
function AVMClass.defaultOf(typeName)
    local default = DEFAULTS[typeName]
    if default == nil then
        return NULL
    end
    return default
end

function newTraits(name, uri, super)
    local traits = { name = name, uri = uri, super = super, isSealed = false }
    for _, field in ipairs(INHERITED_TABLES) do
        traits[field] = {}
    end
    traits.ancestors[traits] = true
    if not super then
        return traits
    end

    for _, field in ipairs(INHERITED_TABLES) do
        copyInto(traits[field], super[field])
    end
    for _, field in ipairs(INHERITED_FIELDS) do
        traits[field] = super[field]
    end
    return traits
end

function copyInto(target, source)
    for key, value in pairs(source) do
        target[key] = value
    end
end

function addMembers(traits, methods, getters, setters)
    for name, method in pairs(methods or {}) do
        traits.methods[name] = method
        traits.kinds[name] = "method"
    end
    for name, getter in pairs(getters or {}) do
        traits.getters[name] = getter
        traits.kinds[name] = "getter"
    end
    for name, setter in pairs(setters or {}) do
        traits.setters[name] = setter
        traits.kinds[name] = traits.kinds[name] or "setter"
    end
end

function addSlots(traits, slots)
    for name, slot in pairs(slots) do
        local typeName, default = slot[1], slot[2]
        traits.kinds[name] = "slot"
        traits.coerce[name] = CONVERTERS[typeName]
        traits.defaults[name] = default
    end
end

function addStatics(class, static, statics)
    for name, value in pairs(statics) do
        if type(value) == "function" then
            static.methods[name] = value
            static.kinds[name] = "method"
        else
            rawset(class, name, value)
            static.kinds[name] = "slot"
        end
    end
end

-- An object of the class is also of the interface, and of the ones that it extends.
function addInterface(traits, interface)
    copyInto(traits.ancestors, getmetatable(interface).instance.ancestors)
end

-- Adds a trait of a file, whose code sees `scope`.
function addTrait(traits, trait, domain, data, scope)
    local name, kind = trait.name, trait.kind
    if kind == "slot" or kind == "const" or kind == "class" then
        addSlotTrait(traits, trait)
        return
    end

    local label = traits.name .. "/" .. name
    if kind == "getter" then
        traits.getters[name] = AVMRuntime.methodOf(domain, data, trait.method, traits, scope, label)
        traits.kinds[name] = "getter"
    elseif kind == "setter" then
        traits.setters[name] = AVMRuntime.methodOf(domain, data, trait.method, traits, scope, label)
        traits.kinds[name] = traits.kinds[name] or "setter"
    else
        traits.methods[name] = lazyMethod(traits, trait, domain, data, scope, label)
        traits.kinds[name] = "method"
    end
end

-- A slot hides what the class above has under its name.
function addSlotTrait(traits, trait)
    local name = trait.name
    traits.kinds[name] = "slot"
    traits.methods[name], traits.getters[name], traits.setters[name] = nil, nil, nil
    traits.slotTypes[name] = trait.type
    traits.coerce[name] = AVMClass.coercionOf(trait.type)
    traits.defaults[name] = slotDefault(trait)
    if trait.slot and trait.slot > 0 then
        traits.slotNames[trait.slot] = name
    end
end

function slotDefault(trait)
    if trait.hasValue then
        return trait.value
    end
    if AVMClass.isAnyType(trait.type) then
        return nil
    end
    return AVMClass.defaultOf(trait.type.name)
end

-- The method, compiled when it is first called; from then on the class of the object it was called
-- on has the compiled one, without this step in between. It is a function made here because each
-- method needs one of its own.
function lazyMethod(traits, trait, domain, data, scope, label)
    local compiled
    local function first(this, ...)
        if not compiled then
            compiled = AVMRuntime.compiled(domain, data, trait.method, traits, scope, label)
            local identity = {}
            AVMClass.lazyOf[compiled], AVMClass.lazyOf[first] = identity, identity
        end
        -- `this` can be of a class below, which has its own copy of the table
        local own = getmetatable(this)
        if own and own.methods and own.methods[trait.name] == first then
            own.methods[trait.name] = compiled
        end
        return compiled(this, ...)
    end
    return first
end

-- The class object of `traits`, and its metatable.
function newClassObject(traits, call)
    local static = newTraits(traits.name .. "$", traits.uri, nil)
    static.instance = traits
    static.__call = call and callable(call) or AVMRuntime.cast
    copyInto(static.methods, AVMNatives.ClassMembers.methods)
    copyInto(static.getters, AVMNatives.ClassMembers.getters)

    local class = setmetatable({}, static)
    traits.class = class
    rawset(class, "__prototype", newPrototype(traits))
    return class, static
end

-- Compiled code gives a `this` to all that it calls, and a class has no use for it.
function callable(call)
    return function(class, _, ...)
        return call(class, ...)
    end
end

-- The object where scripts put what every object of the class gets: MovieClip.prototype.f = ...
function newPrototype(traits)
    local parent = traits.super and rawget(traits.super.class, "__prototype")
    local prototype = { constructor = traits.class }
    return setmetatable(prototype, {
        __index = parent, methods = {}, kinds = {}, coerce = {}, defaults = {}, slotNames = {},
        ancestors = {}, name = "Object", uri = "",
    })
end

-- Sets what the metatable answers with, once all the members are there.
function finish(traits)
    local prototype = traits.class and rawget(traits.class, "__prototype")
    if prototype then
        setmetatable(traits.methods, { __index = prototype })
    end
    traits.__index = indexOf(traits)
    traits.__newindex = newIndexOf(traits)
end

-- The __index of the objects: a table when there are only methods, as it is faster than a function.
-- The functions are made here, one for each class, to have its tables at hand as upvalues: this
-- runs at every read of a name that is not a field.
function indexOf(traits)
    local methods, getters, fallback = traits.methods, traits.getters, traits.fallback
    if fallback then
        return function(object, name)
            local getter = getters[name]
            if getter then
                return getter(object)
            end
            local method = methods[name]
            if method ~= nil then
                return method
            end
            return fallback(object, name)
        end
    end
    if next(getters) == nil then
        return methods
    end
    return function(object, name)
        local getter = getters[name]
        if getter then
            return getter(object)
        end
        return methods[name]
    end
end

-- The same for __newindex, which runs when the name is not a field yet.
function newIndexOf(traits)
    local setters, getters = traits.setters, traits.getters
    if next(setters) == nil and next(getters) == nil then
        return nil
    end
    return function(object, name, value)
        local setter = setters[name]
        if setter then
            setter(object, value)
        elseif getters[name] then
            Report.missing("setter " .. traits.name .. "." .. tostring(name))
        else
            rawset(object, name, value)
        end
    end
end

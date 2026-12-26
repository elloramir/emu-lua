-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What compiled code calls while it runs, by name: the code that avm/compiler.lua and the files of
-- avm/emit/ write calls it `rt`. Here are functions and classes made from bytecode, calls,
-- definitions and types. The rest of AVMRuntime is in avm/runtime/:
--   properties.lua   object[name], and names of objects that nothing is known of
--   loops.lua        for..in and for each..in
--   exceptions.lua   throw, catch, and running a script from outside of any
AVMRuntime = {}

local rawget, rawset, type, getmetatable = rawget, rawset, type, getmetatable
local select = select

local NULL = AVMValues.NULL
local text = AVMValues.text

AVMRuntime.NAN = 0 / 0

-- The traits of what a script writes with no class name: {}, [] and function. Set by
-- avm/classes/object.lua, array.lua and function.lua.
AVMRuntime.ObjectTraits = nil
AVMRuntime.ArrayTraits = nil
AVMRuntime.FunctionTraits = nil

local nameError

-- Functions and classes.

-- The function(this, ...) of method `index`, compiled when it is first called. See
-- AVMCompiler.compile for the rest.
function AVMRuntime.methodOf(domain, data, index, owner, scope, label)
    local compiled
    return function(this, ...)
        if not compiled then
            compiled = AVMRuntime.compiled(domain, data, index, owner, scope, label)
        end
        return compiled(this, ...)
    end
end

-- The same, compiled now if no other call did it before: `scope` is all that changes.
function AVMRuntime.compiled(domain, data, index, owner, scope, label)
    local method = data.methods[index]
    if not method.body then
        return function()
            AVMRuntime.throw("Error", 1001, "The method " .. label .. " is not implemented.")
        end
    end
    if not method.factory then
        method.factory = AVMCompiler.compile(domain, data, method, owner, scope, label)
    end
    return method.factory(scope)
end

-- An array with the arguments of the call.
function AVMRuntime.arrayOf(...)
    local count = select("#", ...)
    local array = { select(2, ...) }
    array[0] = (...)
    array.length = count
    -- select gave them from 2 on, which are the items from 1 on
    return setmetatable(array, AVMRuntime.ArrayTraits)
end

-- A Function object: `fn` is a function(this, ...). With `this`, it always runs on it.
function AVMRuntime.functionOf(fn, this)
    return setmetatable({ __fn = fn, __this = this }, AVMRuntime.FunctionTraits)
end

-- The Function of a function written inside a method, which sees `scope`.
function AVMRuntime.newFunction(unit, index, scope)
    local method = unit.data.methods[index]
    local label = method.label
    if not label then
        label = "function in " .. (unit.owner and unit.owner.name or "script") .. " #" .. index
        method.label = label
    end

    local fn
    if method.factory then
        fn = method.factory(scope)
    else
        fn = AVMRuntime.methodOf(unit.domain, unit.data, index, nil, scope, label)
    end
    local object = AVMRuntime.functionOf(fn)
    object.__length = method.params
    return object
end

-- The class number `index` of the file, under `base`, with its static constructor already run.
function AVMRuntime.newClass(unit, index, base, scope)
    if base == NULL then
        base = nil
    end
    local class = AVMClass.fromBytecode(unit.domain, unit.data, index, base, scope)

    local static = getmetatable(class)
    local chain = static.instance.scope
    local cinit = unit.data.classes[index].cinit
    AVMRuntime.compiled(unit.domain, unit.data, cinit, static, chain, static.name)(class)
    return class
end

-- Calls, and methods as values.

-- A method as a value: a Function that keeps the object it was taken from. The same one every time,
-- or a listener could not be removed.
function AVMRuntime.bind(object, name)
    local traits = getmetatable(object)
    if traits and traits.isXML then
        return AVMXML.get(object, name)
    end
    local fn = object[name]
    if type(object) ~= "table" then
        return AVMRuntime.functionOf(fn, object)
    end
    local identity = AVMClass.lazyOf[fn] or fn

    local bound = rawget(object, "__bound")
    if not bound then
        bound = {}
        rawset(object, "__bound", bound)
    end
    local kept = bound[name]
    if kept and kept.__fn ~= fn and (AVMClass.lazyOf[kept.__fn] or kept.__fn) ~= identity then
        kept = nil
    end
    if not kept then
        kept = AVMRuntime.functionOf(fn, object)
        bound[name] = kept
    end
    return kept
end

-- `value` was just read from `object[name]`: a method is taken as a Function bound to it.
function AVMRuntime.bound(value, object, name)
    if type(value) == "function" then
        return AVMRuntime.bind(object, name)
    end
    return value
end

-- Calls a value of a script. A function that was not taken from an object gets `this`.
function AVMRuntime.call(fn, this, ...)
    if fn == nil or fn == NULL then
        AVMRuntime.throw("TypeError", 1006, "value is not a function.")
    end
    return fn(this, ...)
end

-- obj[name](...), with a name only known now.
function AVMRuntime.callLate(object, name, ...)
    local fn = AVMRuntime.getRaw(object, name)
    if fn == nil or fn == NULL then
        AVMRuntime.throw("TypeError", 1006, text(name) .. " is not a function.")
    end
    return fn(object, ...)
end

-- A class called like a function: MovieClip(x) checks that x is one.
function AVMRuntime.cast(class, _, value)
    local traits = getmetatable(class).instance
    if value == nil or value == NULL then
        return NULL
    end
    if not AVMClass.is(value, traits) then
        AVMRuntime.throw("TypeError", 1034, "Type Coercion failed: cannot convert "
            .. text(value) .. " to " .. AVMClass.qualifiedName(traits) .. ".")
    end
    return value
end

-- Definitions of the domain, by their place in unit.globals.

-- The global object that has definition `index`, kept for the next time. An error when no file
-- loaded defines it.
function AVMRuntime.holder(unit, index)
    local multiname = unit.globals[index]
    local holder = unit.domain:holder(multiname)
    if holder then
        unit.holders[index] = holder
        return holder
    end
    nameError(multiname)
end

-- The value of definition `index`. A class is kept: it never changes.
function AVMRuntime.definition(unit, index)
    local multiname = unit.globals[index]
    local value = unit.domain:value(multiname)
    if value == nil then
        -- `undefined` is a name of the language that no file defines
        if multiname.name ~= "undefined" and not unit.domain:holder(multiname) then
            nameError(multiname)
        end
        return nil
    end
    if type(value) == "function" then
        value = AVMRuntime.bind(unit.domain:holder(multiname), multiname.name)
    end
    if type(value) == "table" and getmetatable(value).instance then
        unit.values[index] = value
    end
    return value
end

-- The object of the scope chain that has a name only known now.
function AVMRuntime.findLate(unit, name)
    for i = #unit.outer, 1, -1 do
        if AVMRuntime.hasProperty(unit.outer[i], name) then
            return unit.outer[i]
        end
    end
    return unit.outer[1]
end

-- Types.

function AVMRuntime.isType(value, class)
    local traits = AVMClass.traitsOf(class)
    return traits ~= nil and AVMClass.is(value, traits)
end

function AVMRuntime.asType(value, class)
    if AVMRuntime.isType(value, class) then
        return value
    end
    return NULL
end

-- Vector.<T>
function AVMRuntime.applyType(class)
    return AVMVector.of(class)
end

-- Arithmetic.

-- Two int multiplied, as 32 bits.
function AVMRuntime.multiplyInts(a, b)
    -- a double holds a product exactly up to 2^53
    local product = a * b
    if product < 2 ^ 53 and product > -2 ^ 53 then
        return AVMValues.int(product)
    end

    -- by halves of 16 bits, so that no bit of the low 32 is lost
    a = a % 2 ^ 32
    local low = (a % 65536) * b
    local high = (math.floor(a / 65536) * b) % 65536
    return AVMValues.int((low % 2 ^ 32 + high * 65536) % 2 ^ 32)
end

function nameError(multiname)
    AVMRuntime.throw("ReferenceError", 1065, "Variable " .. tostring(multiname.name)
        .. " is not defined.")
end

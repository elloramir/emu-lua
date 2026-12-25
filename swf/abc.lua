-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Reads the ActionScript 3 bytecode (a DoABC tag) into its parts: the constant pool, the methods,
-- the classes with their traits, the scripts that define them, and where the code of each method
-- is. The code itself is compiled by avm/compiler.lua when a method first runs, so even a file
-- with a thousand classes only costs one pass over its structure.
--
-- Reference: AVM2 Overview, chapter 4, "The ActionScript Byte Code (abc) format"
-- https://web.archive.org/web/2020/https://www.adobe.com/content/dam/acom/en/devnet/pdf/avm2overview.pdf
Abc = {}

-- The null of the scripts. Undefined is the nil of Lua.
Abc.NULL = {}

local VERSION_SIZE = 4 -- minor and major, in front of everything

-- flags of a method
local HAS_OPTIONAL    = 0x08
local HAS_PARAM_NAMES = 0x80

-- flags of a class
local IS_SEALED     = 0x01
local HAS_PROTECTED = 0x08

-- flag of a trait, once moved down from the 4 high bits of its byte
local HAS_METADATA = 0x04

-- Kind of a trait, by the number the file has for it.
local TRAIT_KINDS = {
    [0] = "slot",
    [1] = "method",
    [2] = "getter",
    [3] = "setter",
    [4] = "class",
    [5] = "function",
    [6] = "const",
}

-- How many entries are read before the frame may be given back.
local METHODS_PER_PAUSE = 256
local CLASSES_PER_PAUSE = 64

-- No traits, no exception handlers: one table for all, only read.
local EMPTY = {}

local band = bit.band

local readMethods, readMethod, skipMetadata, readInstances, readInstance, readClasses, readScripts
local readBodies, readBody, readHandlers, readTraits, readTrait, readTraitValue

-- `bytes` is the payload of the tag without its flags and name. Answers
--   { bytes, pool, methods, instances, classes, scripts }
--   methods    [index from 0] = { params, types, returns, flags, optional, body }
--              params: how many; types: their multinames, false for any; optional: default values,
--              a list of { value }
--   instances  { name, super, interfaces, iinit, traits, isSealed }
--              what the objects of a class have; name, super and interfaces are multinames
--   classes    { cinit, traits }  what the class itself has, at the same index (from 0)
--   scripts    { init, traits }   the last one is the one that runs first
-- A body is { pos, len, locals, exceptions, traits }: pos and len are of its code,
-- inside `bytes`. iinit, cinit, init and the methods of the traits are indices of methods. Inside a
-- job this pauses.
function Abc.read(bytes)
    local reader = AbcReader(bytes, VERSION_SIZE + 1)
    local pool = AbcPool.read(reader)
    local data = { bytes = bytes, pool = pool }

    data.methods = readMethods(reader, pool)
    skipMetadata(reader)
    local count = reader:u30()
    data.instances = readInstances(reader, pool, count)
    data.classes = readClasses(reader, pool, count)
    data.scripts = readScripts(reader, pool)
    readBodies(reader, pool, data.methods)
    return data
end

function readMethods(reader, pool)
    local methods = {}
    for i = 0, reader:u30() - 1 do
        if i % METHODS_PER_PAUSE == 0 then
            Jobs.pause()
        end
        methods[i] = readMethod(reader, pool)
    end
    return methods
end

function readMethod(reader, pool)
    local params = reader:u30()
    local method = { params = params, types = {} }

    -- the signature
    method.returns = pool.multinames[reader:u30()] or false
    for i = 1, params do
        method.types[i] = pool.multinames[reader:u30()] or false
    end
    reader:u30() -- name
    method.flags = reader:u8()

    -- default values, of the last parameters. Each is in a table because it can be undefined, which
    -- is nil and would leave a hole in the list
    if band(method.flags, HAS_OPTIONAL) ~= 0 then
        method.optional = {}
        for i = 1, reader:u30() do
            local value = reader:u30()
            method.optional[i] = { value = AbcPool.constant(pool, reader:u8(), value) }
        end
    end
    if band(method.flags, HAS_PARAM_NAMES) ~= 0 then
        reader:skipU30(params)
    end
    return method
end

function skipMetadata(reader)
    for _ = 1, reader:u30() do
        reader:u30() -- name
        reader:skipU30(reader:u30() * 2) -- keys and values
    end
end

function readInstances(reader, pool, count)
    local instances = {}
    for i = 0, count - 1 do
        if i % CLASSES_PER_PAUSE == 0 then
            Jobs.pause()
        end
        instances[i] = readInstance(reader, pool)
    end
    return instances
end

function readInstance(reader, pool)
    local instance = {
        name = pool.multinames[reader:u30()],
        super = pool.multinames[reader:u30()],
        interfaces = {},
    }
    local flags = reader:u8() -- 0x04, not read, is that it is an interface
    instance.isSealed = band(flags, IS_SEALED) ~= 0
    if band(flags, HAS_PROTECTED) ~= 0 then
        reader:u30() -- protected namespace
    end
    for i = 1, reader:u30() do
        instance.interfaces[i] = pool.multinames[reader:u30()]
    end
    instance.iinit = reader:u30()
    instance.traits = readTraits(reader, pool)
    return instance
end

function readClasses(reader, pool, count)
    local classes = {}
    for i = 0, count - 1 do
        local cinit = reader:u30()
        classes[i] = { cinit = cinit, traits = readTraits(reader, pool) }
    end
    return classes
end

function readScripts(reader, pool)
    local scripts = {}
    for i = 1, reader:u30() do
        local init = reader:u30()
        scripts[i] = { init = init, traits = readTraits(reader, pool) }
    end
    return scripts
end

-- Gives each method its body. Native and interface methods have none.
function readBodies(reader, pool, methods)
    for i = 1, reader:u30() do
        if i % METHODS_PER_PAUSE == 0 then
            Jobs.pause()
        end
        local method = methods[reader:u30()]
        method.body = readBody(reader, pool)
    end
end

function readBody(reader, pool)
    reader:u30() -- max stack
    local locals = reader:u30()
    reader:u30() -- how many scopes it is created with
    reader:u30() -- max scope depth

    local length = reader:u30()
    local body = { pos = reader.pos, len = length, locals = locals }
    reader.pos = reader.pos + length

    body.exceptions = readHandlers(reader, pool)
    body.traits = readTraits(reader, pool)
    return body
end

-- { from, to, target, type, name }: positions inside the code, what is caught (nil for anything)
-- and the variable it goes in.
function readHandlers(reader, pool)
    local count = reader:u30()
    if count == 0 then
        return EMPTY
    end
    local handlers = {}
    for i = 1, count do
        local from, to, target = reader:u30(), reader:u30(), reader:u30()
        handlers[i] = {
            from = from, to = to, target = target,
            type = pool.multinames[reader:u30()],
            name = pool.multinames[reader:u30()],
        }
    end
    return handlers
end

-- { { name, space, kind, slot, type, hasValue, value, method, class } }, with the kinds of
-- TRAIT_KINDS. `type` (a multiname, nil for any) and `value` are of slots, `class` of classes, and
-- `method` of the other kinds.
function readTraits(reader, pool)
    local count = reader:u30()
    if count == 0 then
        return EMPTY
    end
    local traits = {}
    for i = 1, count do
        traits[i] = readTrait(reader, pool)
    end
    return traits
end

function readTrait(reader, pool)
    local multiname = pool.multinames[reader:u30()]

    -- the low 4 bits are the kind, and the high ones the flags
    local byte = reader:u8()
    local flags = math.floor(byte / 16)
    local kind = TRAIT_KINDS[byte % 16]
    local trait = { name = multiname.name, space = multiname.spaces[1], kind = kind }

    -- what it has depends on the kind
    if kind == "slot" or kind == "const" then
        trait.slot = reader:u30()
        trait.type = pool.multinames[reader:u30()]
        trait.value, trait.hasValue = readTraitValue(reader, pool)
    elseif kind == "class" then
        trait.slot = reader:u30()
        trait.class = reader:u30()
    else
        reader:u30() -- slot or dispatch id
        trait.method = reader:u30()
    end

    if band(flags, HAS_METADATA) ~= 0 then
        reader:skipList()
    end
    return trait
end

-- The kind of the value is only there when its index is not 0.
function readTraitValue(reader, pool)
    local index = reader:u30()
    if index == 0 then
        return nil, false
    end
    return AbcPool.constant(pool, reader:u8(), index), true
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The constant pool of a bytecode file: the numbers, strings and names that its code and its
-- classes refer to by index.
-- Reference: AVM2 Overview, chapter 4, sections "Constant pool", "Namespace" and "Multiname"
-- https://web.archive.org/web/2020/https://www.adobe.com/content/dam/acom/en/devnet/pdf/avm2overview.pdf
AbcPool = {}

-- Kind of a constant -> the list of the pool it is in.
local CONSTANT_LISTS = {
    [0x01] = "strings",
    [0x03] = "ints",
    [0x04] = "uints",
    [0x06] = "doubles",
}

-- Kinds of constants that are a value by themselves.
local FALSE = 0x0a
local TRUE  = 0x0b
local NULL  = 0x0c

-- The kind of a private namespace.
AbcPool.PRIVATE = 0x05

-- Kind of a namespace -> who can see what is in it.
local NAMESPACES = {
    [AbcPool.PRIVATE] = "private",
    [0x08] = "public", -- one declared in code, or that of an interface
    [0x16] = "public", -- a package
    [0x17] = "internal",
    [0x18] = "protected",
    [0x19] = "public", -- explicit
    [0x1a] = "protected", -- of the class itself (static)
}

-- Kind of a multiname -> what it has. "Late" is what the code takes from the stack when it runs.
-- The kinds come in pairs: the second one, which the document ends in A, is for the names of
-- attributes of XML.
local MULTINAMES = {
    [0x07] = "name",           -- QName
    [0x0d] = "name",           -- QNameA
    [0x0f] = "late namespace", -- RTQName
    [0x10] = "late namespace", -- RTQNameA
    [0x11] = "late both",      -- RTQNameL
    [0x12] = "late both",      -- RTQNameLA
    [0x09] = "name in set",    -- Multiname
    [0x0e] = "name in set",    -- MultinameA
    [0x1b] = "late name",      -- MultinameL
    [0x1c] = "late name",      -- MultinameLA
    [0x1d] = "generic",        -- TypeName, which the document does not have
}

local IS_ATTRIBUTE = {
    [0x0d] = true, [0x10] = true, [0x12] = true, [0x0e] = true, [0x1c] = true,
}

local readNamespaces, readMultiname

-- { ints, uints, doubles, strings, namespaces, namespaceSets, multinames }. Entry 0 of each list is
-- not in the file, but means a default; every list holds entry i at [i].
--
-- A namespace is { access, uri }, `access` one of the values of NAMESPACES. A multiname is
--   { name, spaces, late, lateSpace, isAttribute, params }
--   spaces     the list of the namespaces it can be in, nil when `lateSpace`
--   late, lateSpace
--              the name, or the namespace, comes from the stack
--   params     of Vector.<int>: the list with the multiname of int
-- multinames[0], "any name", is nil.
function AbcPool.read(reader)
    local pool = {
        ints = { [0] = 0 },
        uints = { [0] = 0 },
        doubles = { [0] = 0 / 0 },
        strings = { [0] = "" },
        namespaces = { [0] = { access = "public", uri = "" } },
        namespaceSets = { [0] = {} },
        multinames = {},
    }

    -- each count includes the entry 0 that is not there
    for i = 1, reader:u30() - 1 do
        pool.ints[i] = reader:s32()
    end
    for i = 1, reader:u30() - 1 do
        pool.uints[i] = reader:u32()
    end
    for i = 1, reader:u30() - 1 do
        pool.doubles[i] = reader:double()
    end
    for i = 1, reader:u30() - 1 do
        pool.strings[i] = reader:string()
    end

    -- the names, which are made of the strings above
    readNamespaces(reader, pool)
    for i = 1, reader:u30() - 1 do
        pool.multinames[i] = readMultiname(reader, pool)
    end
    return pool
end

-- A constant by its kind. Undefined is nil.
function AbcPool.constant(pool, kind, index)
    local list = CONSTANT_LISTS[kind]
    if list then
        return pool[list][index]
    end
    if kind == TRUE then
        return true
    end
    if kind == FALSE then
        return false
    end
    if kind == NULL then
        return Abc.NULL
    end
    return nil
end

-- The namespaces, and then the sets of them.
function readNamespaces(reader, pool)
    for i = 1, reader:u30() - 1 do
        local access = NAMESPACES[reader:u8()] or "public"
        pool.namespaces[i] = { access = access, uri = pool.strings[reader:u30()] }
    end
    for i = 1, reader:u30() - 1 do
        local set = {}
        for k = 1, reader:u30() do
            set[k] = pool.namespaces[reader:u30()]
        end
        pool.namespaceSets[i] = set
    end
end

function readMultiname(reader, pool)
    local code = reader:u8()
    local kind = MULTINAMES[code]
    local multiname = { isAttribute = IS_ATTRIBUTE[code] }

    if kind == "name" then
        multiname.spaces = { pool.namespaces[reader:u30()] }
        multiname.name = pool.strings[reader:u30()]
    elseif kind == "name in set" then
        multiname.name = pool.strings[reader:u30()]
        multiname.spaces = pool.namespaceSets[reader:u30()]
    elseif kind == "late namespace" then
        multiname.name = pool.strings[reader:u30()]
        multiname.lateSpace = true
    elseif kind == "late name" then
        multiname.spaces = pool.namespaceSets[reader:u30()]
        multiname.late = true
    elseif kind == "late both" then
        multiname.late, multiname.lateSpace = true, true
    elseif kind == "generic" then
        -- Vector.<int>: the name of the type, and those of its parameters
        local base = pool.multinames[reader:u30()]
        multiname.name, multiname.spaces = base.name, base.spaces
        multiname.params = {}
        for i = 1, reader:u30() do
            multiname.params[i] = pool.multinames[reader:u30()] or false
        end
    else
        error(("unknown multiname kind %d"):format(code))
    end
    return multiname
end

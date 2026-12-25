-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Functions of plugins in the place of methods of the movie. A patch waits for its class: a plugin
-- is loaded before the movie is, and each file brings its own classes.
--
-- All the calls of a script go through the table of methods of a class (avm/class.lua), and the
-- classes under it have copies of that table. The method is changed there, once, for a function
-- that stays for good and asks the patches there are at the time: a script can have kept it as a
-- listener, and has to find the same one to remove it.
Patches = {}

local waiting = {} -- "game.Avatar" -> list of patches
local entries = setmetatable({}, { __mode = "kv" }) -- what stands for a method -> its entry

local onClass, apply, ownerOf, newEntry, replaceUnder, isSame, rebuild, link, take

-- `fn(original, this, ...)` runs instead of the method, static or not, and answers for it.
-- `original` is a function(this, ...). Answers the patch, for Patches.remove.
function Patches.add(className, method, fn)
    assert(type(fn) == "function", "a patch has to be a function")
    className = className:gsub("::", ".")
    local patch = {
        className = className,
        method = method,
        fn = fn,
        entries = {}, -- where it was put, one for each class with that name
    }
    waiting[className] = waiting[className] or {}
    table.insert(waiting[className], patch)
    AVMClass.onMade = onClass

    for traits in pairs(AVMClass.made) do
        if Patches.nameOf(traits) == className then
            apply(patch, traits)
        end
    end
    return patch
end

function Patches.remove(patch)
    take(waiting[patch.className], patch)
    for _, entry in ipairs(patch.entries) do
        take(entry.patches, patch)
        rebuild(entry)
    end
end

-- "flash.display.Sprite"
function Patches.nameOf(traits)
    return (AVMClass.qualifiedName(traits):gsub("::", "."))
end

function onClass(traits)
    for _, patch in ipairs(waiting[Patches.nameOf(traits)] or {}) do
        apply(patch, traits)
    end
end

function apply(patch, traits)
    local name = patch.method
    local owner = ownerOf(traits, name)
    if not owner then
        Report.note("there is no method to patch: " .. patch.className .. "." .. name)
        return
    end

    -- one that came from the class above is changed only from this one down
    local entry = entries[owner.methods[name]]
    if not entry or entry.className ~= patch.className then
        entry = newEntry(patch, owner)
    end
    table.insert(entry.patches, patch)
    table.insert(patch.entries, entry)
    rebuild(entry)
end

-- The traits that have a method: those of the objects, or else those of the class itself, where the
-- static ones are. Nil for none.
function ownerOf(traits, name)
    if rawget(traits.methods, name) then
        return traits
    end
    local static = getmetatable(traits.class)
    return rawget(static.methods, name) and static or nil
end

-- Puts a function that calls entry.run in the place of the method.
function newEntry(patch, owner)
    local method = owner.methods[patch.method]
    local entry = {
        className = patch.className,
        original = method,
        patches = {},
        run = method, -- the patches, one over the other
    }
    local function patched(this, ...)
        return entry.run(this, ...)
    end
    entries[patched] = entry
    owner.methods[patch.method] = patched
    replaceUnder(owner, patch.method, method, patched)
    return entry
end

-- The same in the classes under it that have that method, and not one of their own.
function replaceUnder(owner, name, method, patched)
    for traits in pairs(AVMClass.made) do
        if traits.ancestors[owner] and isSame(rawget(traits.methods, name), method) then
            traits.methods[name] = patched
        end
    end
end

-- A method is another function once it is compiled, and each class has the one or the other.
function isSame(a, b)
    local lazyOf = AVMClass.lazyOf
    return a ~= nil and (lazyOf[a] or a) == (lazyOf[b] or b)
end

-- The last patch is the first to be called.
function rebuild(entry)
    entry.run = entry.original
    for _, patch in ipairs(entry.patches) do
        entry.run = link(patch.fn, entry.run)
    end
end

function link(fn, original)
    return function(this, ...)
        return fn(original, this, ...)
    end
end

-- Takes an item out of a list.
function take(list, item)
    for i = #list, 1, -1 do
        if list[i] == item then
            table.remove(list, i)
        end
    end
end

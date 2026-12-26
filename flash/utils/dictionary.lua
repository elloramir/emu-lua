-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.utils.Dictionary, whose keys can be objects: the mark tells the machine to take them as
-- they are, and not by their text.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/utils/Dictionary.html

local init, weakOf

-- traits of a class of Dictionary -> the same with weak keys. Not by weak keys: the class of a file
-- that extends Dictionary is something nobody does.
local weakTraits = {}

-- new Dictionary(weakKeys). With weak keys, one that nothing else refers to goes away.
function init(this, hasWeakKeys)
    if hasWeakKeys == true then
        setmetatable(this, weakOf(getmetatable(this)))
    end
end

-- The traits of an object are its metatable, and that is where Lua looks for its mode.
function weakOf(traits)
    local weak = weakTraits[traits]
    if not weak then
        weak = {}
        for name, value in pairs(traits) do
            weak[name] = value
        end
        weak.__mode = "k"
        weakTraits[traits] = weak
    end
    return weak
end

Bridge.Dictionary = { isDictionary = true, init = init }

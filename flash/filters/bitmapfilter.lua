-- Copyright 2026 Elloramir.
-- All rights reserved.

-- flash.filters.BitmapFilter, the class above the ones of flash/filters/types.lua.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/filters/BitmapFilter.html
local methods = {}

function methods.clone(this)
    local traits = getmetatable(this)
    local copy = AVMClass.allocate(traits)
    for name in pairs(traits.defaults) do
        copy[name] = this[name]
    end
    return copy
end

Bridge.BitmapFilter = { methods = methods }

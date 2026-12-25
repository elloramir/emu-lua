-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What the user can choose, as fields of Settings: the menu of the window (player/ui/appmenu.lua)
-- changes them, and who they are about reads them when it needs to. They are kept in the save
-- directory.
Settings = {
    -- how it is drawn
    vsync = false, -- never more frames than the monitor shows
    maxFps = 144, -- frames in a second, 0 for no limit
    smoothMotion = true, -- what moves is drawn on its way between two frames of the movie
    softFilters = true, -- blurs, glows and shadows
    samples = 4, -- of the antialiasing, 0 for none

    -- how it is loaded
    lazyShapes = true, -- a file shows at once, and its shapes as they are made
    cache = true, -- what is downloaded is kept

    -- the window
    showsBar = true,
    showsFps = true,
    recent = {}, -- addresses that were opened, the last one first

    -- name -> whether it is on (api/plugins.lua). The ones that come with the program start off
    plugins = { inspect = false, packets = false },
}

local PATH = "settings.json" -- in the save directory
local MAX_RECENT = 8

local names = {} -- of the fields that are kept
for name in pairs(Settings) do
    names[#names + 1] = name
end

-- Reads what was kept. One with another type than it should have is left as it is here.
function Settings.load()
    local text = love.filesystem.read(PATH)
    if not text then
        return
    end
    local ok, kept = pcall(Json.decode, text)
    if not ok or type(kept) ~= "table" then
        return
    end
    for _, name in ipairs(names) do
        if type(kept[name]) == type(Settings[name]) then
            Settings[name] = kept[name]
        end
    end
end

function Settings.save()
    local kept = {}
    for _, name in ipairs(names) do
        kept[name] = Settings[name]
    end
    love.filesystem.write(PATH, Json.encode(kept))
end

-- Puts an address in front of the recent ones.
function Settings.remember(address)
    local recent = { address }
    for _, old in ipairs(Settings.recent) do
        if old ~= address and #recent < MAX_RECENT then
            recent[#recent + 1] = old
        end
    end
    Settings.recent = recent
    Settings.save()
end

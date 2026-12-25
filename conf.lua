-- Copyright 2026 Elloramir.
-- All rights reserved.

-- LÖVE reads this file before main.lua.
-- Reference: https://love2d.org/wiki/Config_Files

function love.conf(t)
    t.identity = "emu-lua" -- save directory, where the cache of downloads is

    t.window.title     = "emu-lua"
    t.window.width     = 960
    t.window.height    = 550
    t.window.resizable = true
    t.window.vsync     = true
    t.window.msaa      = 4
    t.window.stencil   = 8 -- bits, for the masks
end

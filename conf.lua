-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- LÖVE reads this file before main.lua.
-- Reference: https://love2d.org/wiki/Config_Files

-- The movie is drawn on a canvas with its own antialiasing and stencil (render/backdrop.lua): the
-- window needs none.
function love.conf(t)
    t.identity = "emu-lua" -- save directory, where the cache of downloads is

    t.window.title     = "emu-lua"
    t.window.width     = 960
    t.window.height    = 550
    t.window.resizable = true
    t.window.vsync     = false -- main.lua sets what the user chose
end

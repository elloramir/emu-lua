-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What makes the API of Flash work, and no script ever sees: frames, events, input, network, fonts.
--
-- It is loaded before flash/, whose files use this one while they load. Three of its files are the
-- other way around, and flash/init.lua loads them: player/display/nodeplace.lua,
-- player/display/graphicshape.lua and player/input/keycodes.lua.

-- what the user chose
require("player.settings")

-- what the classes of Flash are made with
require("player.bytebuffer")
require("player.bytemethods")
require("player.clock")
require("player.events")
require("player.script")
require("player.filters")
require("player.media")
require("player.display.bitmappixels")
require("player.text.fontface")
require("player.text.fontbook")
require("player.text.htmltext")
require("player.text.textlayout")
require("player.text.textmesh")

-- a file put to run, and its frames
require("player.symbol")
require("player.movie")
require("player.player")

-- network
require("player.net.http")
require("player.net.socketlink")
require("player.net.movieloader")

-- mouse and keyboard
require("player.input.modifiers")
require("player.input.pointer")
require("player.input.focus")
require("player.input.textediting")
require("player.input.input")

-- the menu of the window
require("player.launcher")
require("player.ui.gui")
require("player.ui.pluginmenu")
require("player.ui.appmenu")

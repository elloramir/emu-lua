-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What mods are made with: folders of the user in shared/mod/, each with an init.lua. The rest of
-- the program knows only Hooks and Net, which cost nothing while no mod asks for anything.
-- shared/mod/ of this repository has two to learn from.

require("api.hooks")
require("api.patches")
require("api.net")
require("api.game")

-- the folders. The window that turns them on and off is player/ui/modmenu.lua
require("api.mod")
require("api.mods")

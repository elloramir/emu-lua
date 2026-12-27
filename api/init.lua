-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What plugins are made with: folders of the user in plugins/, each with an init.lua. The rest of
-- the program knows only Hooks and Net, which cost nothing while no plugin asks for anything.
-- plugins/ of this repository has two to learn from.

require("api.hooks")
require("api.patches")
require("api.net")
require("api.game")

-- the folders. The window that turns them on and off is player/ui/pluginmenu.lua
require("api.legacy")
require("api.plugin")
require("api.plugins")

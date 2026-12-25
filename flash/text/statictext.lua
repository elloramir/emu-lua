-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.text.StaticText: a text that the author of the file wrote and no script can change. Its
-- node is a GraphicShape, as it is drawn like any shape (see classNameOf in player/script.lua).
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/text/StaticText.html
local rawget = rawget

local getters = {}

function getters.text(this)
    local node = rawget(this, "__node")
    return node.file and node.file:staticText(node.character) or ""
end

Bridge.StaticText = { getters = getters }

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.ui.ContextMenuItem: one line of ContextMenu.customItems.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/ui/ContextMenuItem.html

local init

function init(this, caption, separatorBefore, enabled, visible)
    this.caption = caption or ""
    this.separatorBefore = separatorBefore or false
    this.enabled = enabled ~= false
    this.visible = visible ~= false
end

Bridge.ContextMenuItem = {
    init = init,
    slots = {
        caption = { "String", "" }, separatorBefore = { "Boolean", false },
        enabled = { "Boolean", true }, visible = { "Boolean", true },
    },
}

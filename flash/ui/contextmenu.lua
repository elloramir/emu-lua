-- Copyright 2026 Elloramir.
-- All rights reserved.

-- flash.ui.ContextMenu: the menu of the right button. Scripts can fill one with ContextMenuItems,
-- but it is never shown: the right button does nothing in this player.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/ui/ContextMenu.html
local NULL = AVMValues.NULL

local methods = {}

local init

function methods.hideBuiltInItems()
end

function init(this)
    this.customItems = AVMArray.empty()
    this.builtInItems = AVMClass.construct(AVMNatives.Object)
end

Bridge.ContextMenu = {
    init = init,
    slots = { customItems = { "object", NULL }, builtInItems = { "object", NULL } },
    methods = methods,
}

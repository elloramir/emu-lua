-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.ui.Mouse. The cursor that a script asks for is in Pointer.cursor, and
-- player/input/pointer.lua shows it.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/ui/Mouse.html
local statics = { supportsCursor = true, supportsNativeCursor = false }
local staticGetters, staticSetters = {}, {}

function statics.hide()
    love.mouse.setVisible(false)
end

function statics.show()
    love.mouse.setVisible(true)
end

function staticGetters.cursor()
    return Pointer.cursor or "auto"
end

function staticSetters.cursor(_, value)
    Pointer.cursor = value ~= "auto" and value or nil
end

Bridge.Mouse = {
    statics = statics,
    staticGetters = staticGetters,
    staticSetters = staticSetters,
}

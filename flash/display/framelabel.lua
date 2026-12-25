-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.FrameLabel: a name in a timeline and its frame, from 1. MovieClip.currentLabels has
-- a list of them.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/FrameLabel.html
local NULL = AVMValues.NULL

local init

function init(this, name, frame)
    this.name, this.frame = name, frame
end

Bridge.FrameLabel = {
    slots = { name = { "String", NULL }, frame = { "int", 0 } },
    init = init,
}

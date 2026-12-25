-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.Scene: a part of a timeline. A clip has only one: see MovieClip.scenes.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/Scene.html
local NULL = AVMValues.NULL

Bridge.Scene = {
    slots = {
        name = { "String", "Scene 1" }, labels = { "object", NULL }, numFrames = { "int", 0 },
    },
}

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.media.SoundTransform: a volume (0 to 1) and a pan (-1 is left, 1 is right). Only the volume
-- is used, see player/media.lua.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/media/SoundTransform.html

local init

function init(this, volume, pan)
    this.volume, this.pan = volume or 1, pan or 0
end

Bridge.SoundTransform = {
    init = init,
    slots = {
        volume = { "Number", 1 }, pan = { "Number", 0 }, leftToLeft = { "Number", 1 },
        leftToRight = { "Number", 0 }, rightToLeft = { "Number", 0 },
        rightToRight = { "Number", 1 },
    },
}

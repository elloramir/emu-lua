-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.media.SoundMixer: all the sounds at once.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/media/SoundMixer.html
local media = AVMNatives.package("flash.media")

local statics, staticGetters, staticSetters = {}, {}, {}

function statics.stopAll()
    Media.stopAll()
end

function staticGetters.soundTransform()
    if not Media.mixer then
        Media.mixer = AVMClass.construct(media.SoundTransform)
    end
    return Media.mixer
end

function staticSetters.soundTransform(_, value)
    Media.mixer = value
    Media.applyMixer()
end

Bridge.SoundMixer = {
    statics = statics,
    staticGetters = staticGetters,
    staticSetters = staticSetters,
}

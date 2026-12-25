-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.media.SoundChannel: one sound being heard, what Sound.play answers. What it keeps is told
-- in player/media.lua, which plays it.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/media/SoundChannel.html
local rawget, rawset = rawget, rawset
local NULL = AVMValues.NULL

local media = AVMNatives.package("flash.media")

local getters, setters = {}, {}

-- In milliseconds.
function getters.position(this)
    local source = rawget(this, "__source")
    if source then
        return source:tell() * 1000
    end
    return rawget(this, "__position") or 0
end

function getters.soundTransform(this)
    local transform = rawget(this, "__transform")
    if not transform then
        transform = AVMClass.construct(media.SoundTransform)
        rawset(this, "__transform", transform)
    end
    return transform
end

function setters.soundTransform(this, value)
    rawset(this, "__transform", value ~= NULL and value or nil)
    Media.applyVolume(this)
end

Bridge.SoundChannel = {
    slots = { leftPeak = { "Number", 0 }, rightPeak = { "Number", 0 } },
    methods = { stop = Media.stop },
    getters = getters,
    setters = setters,
}

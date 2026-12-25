-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.media.Sound: a sound of a SWF, for a class that is linked to one, or an mp3 that a script
-- loads. What it plays is a SoundData of LÖVE (https://love2d.org/wiki/SoundData): `__data` for
-- what was loaded. While it loads, `__request` is the request and `__waiting` the channels that
-- were asked to play too soon.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/media/Sound.html
local rawget, rawset = rawget, rawset
local NULL = AVMValues.NULL

local media = AVMNatives.package("flash.media")

local OK = 200

local decoded = setmetatable({}, { __mode = "k" }) -- file -> id -> SoundData, false for none

local methods, getters = {}, {}

local init, onResponse, playWaiting, dataOf, dataOfSymbol, decode, soundDataOf

-- In milliseconds.
function getters.length(this)
    local data = dataOf(this)
    return data and data:getDuration() * 1000 or 0
end

function methods.load(this, request)
    this.url = request.url
    rawset(this, "__request", Http.request(request.url, nil, onResponse, this))
end

function methods.close(this)
    local request = rawget(this, "__request")
    if request then
        Http.cancel(request)
        rawset(this, "__request", nil)
    end
end

-- `startTime` is in milliseconds. `loops` is how many times it is heard; 0 is the same as 1.
function methods.play(this, startTime, loops, soundTransform)
    local channel = AVMClass.construct(media.SoundChannel)
    if soundTransform ~= nil and soundTransform ~= NULL then
        rawset(channel, "__transform", soundTransform)
    end
    rawset(channel, "__start", math.max(0, AVMValues.number(startTime or 0)) / 1000)
    rawset(channel, "__loops", math.max(0, AVMValues.int(loops or 0) - 1))

    local data = dataOf(this)
    if data then
        Media.play(channel, data)
    elseif rawget(this, "__request") then
        local waiting = rawget(this, "__waiting") or {}
        waiting[#waiting + 1] = channel
        rawset(this, "__waiting", waiting)
    end
    return channel
end

function onResponse(response, sound)
    rawset(sound, "__request", nil)
    local data = response.code == OK and soundDataOf({ mp3 = response.body })
    if not data then
        Events.fireIoError(sound, "Error #2032: Stream Error.", 2032)
        return
    end

    local size = #response.body
    rawset(sound, "__data", data)
    sound.bytesLoaded, sound.bytesTotal = size, size
    Events.fire(sound, "Event", "open")
    Events.fire(sound, "ProgressEvent", "progress", false,
        { bytesLoaded = size, bytesTotal = size })
    Events.fire(sound, "Event", "complete")
    playWaiting(sound, data)
end

function playWaiting(sound, data)
    for _, channel in ipairs(rawget(sound, "__waiting") or {}) do
        Media.play(channel, data)
    end
    rawset(sound, "__waiting", nil)
end

-- What a Sound plays: what it loaded, or the sound its class is linked to. Nil for nothing.
function dataOf(sound)
    local data = rawget(sound, "__data")
    if data then
        return data
    end
    local symbol = Movie.symbolOf(getmetatable(sound))
    return symbol and dataOfSymbol(symbol.movie.file, symbol.id) or nil
end

-- Decoded only once for each file.
function dataOfSymbol(file, id)
    local kept = decoded[file]
    if not kept then
        kept = {}
        decoded[file] = kept
    end
    if kept[id] == nil then
        kept[id] = soundDataOf(file:sound(id))
    end
    return kept[id]
end

-- The SoundData of what SwfSound.read gives ({ mp3 } or { pcm, bits, channels, rate }), or false.
function soundDataOf(sound)
    if not sound or not love.sound then
        return false
    end
    local isDecoded, data = pcall(decode, sound)
    return isDecoded and data or false
end

function decode(sound)
    if sound.mp3 then
        return love.sound.newSoundData(love.filesystem.newFileData(sound.mp3, "sound.mp3"))
    end
    local size = sound.bits / 8 * sound.channels -- bytes that one sample of all channels takes
    local count = math.floor(#sound.pcm / size)
    local data = love.sound.newSoundData(count, sound.rate, sound.bits, sound.channels)
    ffi.copy(data:getFFIPointer(), sound.pcm, count * size)
    return data
end

function init(this, request, context)
    if request ~= nil and request ~= NULL then
        -- `load` here has no use for the context, but a class that overrides it is given it
        this:load(request, context)
    end
end

Bridge.Sound = {
    init = init,
    slots = {
        bytesLoaded = { "uint", 0 }, bytesTotal = { "uint", 0 },
        isBuffering = { "Boolean", false }, url = { "String", NULL },
    },
    methods = methods,
    getters = getters,
}

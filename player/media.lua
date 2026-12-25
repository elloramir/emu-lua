-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What is being heard now, over love.audio (https://love2d.org/wiki/Source). Each sound that plays
-- is a SoundChannel, which keeps here:
--   __source      the Source of LÖVE, nil when it is not playing
--   __start       where to start, in seconds
--   __loops       how many times it still starts again
--   __position    where it stopped, in milliseconds
--   __transform   its SoundTransform, nil until somebody asks for it
-- Of a SoundTransform only the volume is heard. There is no microphone or video.
Media = {}

-- The SoundTransform over all the channels (SoundMixer.soundTransform); nil or null for none.
Media.mixer = nil

local rawget, rawset = rawget, rawset
local NULL = AVMValues.NULL

local playing = {} -- channel -> true

local finish

-- Starts a channel. `data` is a SoundData.
function Media.play(channel, data)
    if not love.audio then
        return
    end
    local source = love.audio.newSource(data)
    rawset(channel, "__source", source)
    local from = rawget(channel, "__start")
    if from > 0 and from < source:getDuration() then
        source:seek(from)
    end
    playing[channel] = true
    Media.applyVolume(channel)
    source:play()
end

function Media.stop(channel)
    local source = rawget(channel, "__source")
    if source then
        rawset(channel, "__position", rawget(channel, "__position") or source:tell() * 1000)
        source:stop()
        source:release()
        rawset(channel, "__source", nil)
    end
    playing[channel] = nil
end

function Media.stopAll()
    for channel in pairs(playing) do
        Media.stop(channel)
    end
end

-- To call when the transform of a channel is another. Does nothing for one that is not playing.
function Media.applyVolume(channel)
    local source = rawget(channel, "__source")
    if not source then
        return
    end
    local own, mixer = rawget(channel, "__transform"), Media.mixer
    local volume = own and own.volume or 1
    if mixer and mixer ~= NULL then
        volume = volume * mixer.volume
    end
    source:setVolume(math.max(0, math.min(1, volume)))
end

function Media.applyMixer()
    for channel in pairs(playing) do
        Media.applyVolume(channel)
    end
end

-- Once an update: what ended starts again or says so.
function Media.update()
    local ended = nil
    for channel in pairs(playing) do
        local source = rawget(channel, "__source")
        if not source:isPlaying() then
            local loops = rawget(channel, "__loops")
            if loops > 0 then
                rawset(channel, "__loops", loops - 1)
                source:seek(0)
                source:play()
            else
                ended = ended or {}
                ended[#ended + 1] = channel
            end
        end
    end

    -- after the loop: a listener can start other sounds, and `playing` would change under it
    if ended then
        for _, channel in ipairs(ended) do
            finish(channel)
        end
    end
end

function finish(channel)
    rawset(channel, "__position", rawget(channel, "__source"):getDuration() * 1000)
    Media.stop(channel)
    Events.fire(channel, "Event", "soundComplete")
end

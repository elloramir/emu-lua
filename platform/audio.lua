-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What is heard. The samples of a sound are kept once, and each time it is heard is a voice:
--   local sound = Audio.decodeMp3(bytes)
--   local voice = Audio.newVoice(sound)
--   voice:play()
Audio = {}

local Samples = Object:extend()
local Voice = Object:extend()

local take

-- From the bytes of an mp3. An error when they can not be read.
function Audio.decodeMp3(bytes)
    return Samples(Native.emu_sound_decode_mp3(bytes, #bytes))
end

-- From samples as they are: `bits` is 8, from 0 to 255, or 16, with a sign.
function Audio.fromSamples(bytes, rate, bits, channels)
    return Samples(Native.emu_sound_new(bytes, #bytes, rate, bits, channels))
end

function Audio.newVoice(sound)
    return Voice(sound)
end

function Samples:new(handle)
    self.handle = take(handle, Native.emu_sound_free)
end

-- In seconds.
function Samples:duration()
    return Native.emu_sound_duration(self.handle)
end

function Voice:new(sound)
    self.sound = sound
    self.handle = take(Native.emu_voice_new(sound.handle), Native.emu_voice_free)
end

-- From where it is. One that gets to its end goes back to the start, and stops.
function Voice:play()
    Native.emu_voice_play(self.handle)
end

function Voice:isPlaying()
    return Native.emu_voice_is_playing(self.handle) ~= 0
end

function Voice:seek(seconds)
    Native.emu_voice_seek(self.handle, seconds)
end

-- In seconds.
function Voice:tell()
    return Native.emu_voice_tell(self.handle)
end

-- From 0 to 1.
function Voice:setVolume(volume)
    Native.emu_voice_set_volume(self.handle, volume)
end

-- It is not heard any more, and can not be used again.
function Voice:release()
    Native.emu_voice_free(ffi.gc(self.handle, nil))
    self.handle = nil
end

function take(handle, free)
    if handle == nil then
        error(ffi.string(Native.emu_error()), 3)
    end
    return ffi.gc(handle, free)
end

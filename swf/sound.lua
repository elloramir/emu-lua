-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The sounds of a SWF (DefineSound): mp3, raw PCM and ADPCM. Nellymoser and Speex are not read.
-- Reference: SWF File Format Specification 19, chapter 11, "DefineSound" and "ADPCM compression"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
SwfSound = {}

-- formats
local RAW        = 0 -- in the byte order of the machine that made the file: taken as little endian
local ADPCM      = 1
local MP3        = 2
local RAW_LITTLE = 3

local RATES = { [0] = 5512, 11025, 22050, 44100 } -- samples per second

-- After the id: a byte with the format, the rate, the size and the channels, the count of samples
-- (4 bytes) and the data. That of an mp3 starts with the samples to skip (2 bytes).
local FORMAT_AT = 3
local DATA_AT = 8
local MP3_SKIP = 2

-- ADPCM: how much a code changes the sample, by the index of the step (from 0).
local STEPS = {
    7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66,
    73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408,
    449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066,
    2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630,
    9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794,
    32767,
}

-- How the index of the step moves after a code, by the bits of a code and then the code without its
-- sign.
local MOVES = {
    [2] = { [0] = -1, 2 },
    [3] = { [0] = -1, -1, 2, 4 },
    [4] = { [0] = -1, -1, -1, -1, 2, 4, 6, 8 },
    [5] = { [0] = -1, -1, -1, -1, -1, -1, -1, -1, 1, 2, 4, 6, 8, 10, 13, 16 },
}

local CODES_PER_BLOCK = 4095 -- for each channel, after the first sample
local MIN_CODE_BITS = 2 -- the file stores the number of bits of a code less 2
local LAST_STEP = 88 -- the biggest index of STEPS, from 0

local decodeAdpcm, startBlock, decodeCodes, decodeCode, readBits, toSigned, putSample

-- `bytes` is the tag, from the id on. Answers { mp3 = text of the file } or
-- { pcm = text, rate, bits, channels }, or nil.
function SwfSound.read(bytes)
    if #bytes < DATA_AT then
        return nil
    end

    -- 4 bits of format, 2 of rate, 1 of size and 1 of channels
    local flags = bytes:byte(FORMAT_AT)
    local format = math.floor(flags / 16)
    local rate = RATES[math.floor(flags / 4) % 4]
    local is16Bits = math.floor(flags / 2) % 2 == 1
    local channels = flags % 2 + 1

    if format == MP3 then
        return { mp3 = bytes:sub(DATA_AT + MP3_SKIP) }
    end
    local data = bytes:sub(DATA_AT)
    if format == RAW or format == RAW_LITTLE then
        return { pcm = data, rate = rate, bits = is16Bits and 16 or 8, channels = channels }
    end
    if format == ADPCM then
        return { pcm = decodeAdpcm(data, channels), rate = rate, bits = 16, channels = channels }
    end
    return nil
end

-- The samples, 16 bits little endian, of ADPCM data. The data has no count of its blocks: it ends
-- where the bits do.
function decodeAdpcm(data, channels)
    local decoder = {
        -- the bits still to be read: `heldCount` of them, the low ones of `held`, and then the
        -- bytes from `position` on
        data = data,
        position = 1,
        held = 0,
        heldCount = 0,

        channels = channels,
        codeBits = nil, -- how long a code is; its highest bit is the sign, `signBit`
        signBit = nil,
        moves = nil,    -- the list of MOVES for that length
        samples = {}, -- channel -> its last sample
        indexes = {}, -- channel -> its place in STEPS, from 0
        out = {},     -- the samples as text
    }
    local size = readBits(decoder, 2)
    if not size then
        return ""
    end
    decoder.codeBits = size + MIN_CODE_BITS
    decoder.signBit = 2 ^ (decoder.codeBits - 1)
    decoder.moves = MOVES[decoder.codeBits]

    local hasMore = true
    while hasMore do
        hasMore = startBlock(decoder) and decodeCodes(decoder)
    end
    return table.concat(decoder.out)
end

-- A block starts with a whole sample and the index of its step for each channel. False at the end
-- of the data.
function startBlock(decoder)
    for channel = 1, decoder.channels do
        local first, index = readBits(decoder, 16), readBits(decoder, 6)
        if not index then
            return false
        end
        decoder.samples[channel] = toSigned(first)
        decoder.indexes[channel] = index
        putSample(decoder, decoder.samples[channel])
    end
    return true
end

-- The rest of the block, a code of each channel in turn. False at the end of the data.
function decodeCodes(decoder)
    for _ = 1, CODES_PER_BLOCK do
        for channel = 1, decoder.channels do
            local code = readBits(decoder, decoder.codeBits)
            if not code then
                return false
            end
            decodeCode(decoder, channel, code)
        end
    end
    return true
end

-- A code is a sign and an amount: how much of the step the sample goes up or down. It also moves
-- the step, for the next code of the channel.
function decodeCode(decoder, channel, code)
    local index = decoder.indexes[channel]
    local signBit = decoder.signBit
    local amount = code % signBit

    -- half a unit more than the amount, rounded towards zero
    local delta = math.floor(STEPS[index + 1] * (amount * 2 + 1) / signBit)
    if code >= signBit then
        delta = -delta
    end
    local sample = math.max(-32768, math.min(32767, decoder.samples[channel] + delta))
    decoder.samples[channel] = sample
    putSample(decoder, sample)

    local moved = index + decoder.moves[amount]
    decoder.indexes[channel] = math.max(0, math.min(LAST_STEP, moved))
end

-- The next `n` bits as a number, the first one the highest. Nil when there are not that many. It is
-- not Reader:bits because this runs for each sample, and with that one a sound takes twice as long.
function readBits(decoder, n)
    while decoder.heldCount < n do
        local byte = decoder.data:byte(decoder.position)
        if not byte then
            return nil
        end
        decoder.position = decoder.position + 1
        decoder.held = (decoder.held * 256 + byte) % 2 ^ 32
        decoder.heldCount = decoder.heldCount + 8
    end
    decoder.heldCount = decoder.heldCount - n
    return math.floor(decoder.held / 2 ^ decoder.heldCount) % 2 ^ n
end

function toSigned(value)
    if value >= 32768 then
        return value - 65536
    end
    return value
end

function putSample(decoder, sample)
    sample = sample % 65536
    decoder.out[#decoder.out + 1] = string.char(sample % 256, math.floor(sample / 256))
end

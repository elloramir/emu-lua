-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Reads the tags of a timeline (the main one of a file, or the one inside a sprite) into a Timeline
-- (swf/timeline.lua).
--
-- For a sprite, only the place and the label of each frame are read at once. Its operations are
-- read when the display list of the frame is first made (Tags.frameOps), and are not kept: the
-- skeleton of a game character has 1888 frames and shows a hundred of them; read whole, its
-- operations took 11 MB.
-- Reference: SWF File Format Specification 19, chapter 2, "Tag format"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
Tags = {}

local END            = 0
local SHOW_FRAME     = 1
local SET_BACKGROUND = 9
local FRAME_LABEL    = 43

local TAGS_PER_PAUSE = 64 -- how many are read before the frame may be given back

local newList

-- Reads the tags from `reader` up to `stop`. With `isRoot`, the characters they define go to
-- `file` and the operations are kept: the main timeline is short, and read while the file loads.
function Tags.timeline(file, reader, stop, isRoot)
    local timeline = Timeline(file)
    local count = 0 -- tags read

    -- the frame being read
    local ops = newList(isRoot)
    local label = nil
    local hasOps = false
    local frameStart = reader.pos

    while reader.pos < stop do
        count = count + 1
        if count % TAGS_PER_PAUSE == 0 then
            Jobs.pause()
        end

        local tagStart = reader.pos
        local tagType, length = reader:tagHeader()
        local nextTag = reader.pos + length
        if tagType == END then
            break
        end

        if Ops.TAGS[tagType] then
            hasOps = true
            if ops then
                ops[#ops + 1] = Ops.parse(reader, tagType)
            end
        elseif tagType == SHOW_FRAME then
            -- close this frame -> the next one starts after the tag
            timeline:addFrame(ops, label, frameStart, tagStart)
            ops = newList(isRoot)
            label = nil
            hasOps = false
            frameStart = nextTag
        elseif tagType == FRAME_LABEL then
            label = reader:string()
        elseif tagType == SET_BACKGROUND then
            file.background = file.background or reader:color(false)
        elseif isRoot then
            file:define(tagType, reader.pos, length)
        end
        reader.pos = nextTag
    end

    -- a last frame that was not shown still counts when it has operations or is the only one
    if hasOps or #timeline.frames == 0 then
        timeline:addFrame(ops, label, frameStart, reader.pos)
    end
    return timeline
end

-- The operations of a frame of a timeline of `file`, read from where Tags.timeline found it.
function Tags.frameOps(file, frame)
    local reader = Reader(file.body, frame.from)
    local ops = {}
    while reader.pos < frame.to do
        local tagType, length = reader:tagHeader()
        local nextTag = reader.pos + length
        if Ops.TAGS[tagType] then
            ops[#ops + 1] = Ops.parse(reader, tagType)
        end
        reader.pos = nextTag
    end
    return ops
end

-- The operations of a new frame, or nil when they are not kept.
function newList(isKept)
    if isKept then
        return {}
    end
    return nil
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The display list operations of a timeline: place, move and remove an object at a depth.
-- swf/timeline.lua applies them.
-- Reference: SWF File Format Specification 19, chapter 3, "Display list tags"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
Ops = {}

local PLACE_OBJECT   = 4
local REMOVE_OBJECT  = 5
local PLACE_OBJECT2  = 26
local REMOVE_OBJECT2 = 28
local PLACE_OBJECT3  = 70

-- The tags Ops.parse reads.
Ops.TAGS = {
    [PLACE_OBJECT]   = true,
    [REMOVE_OBJECT]  = true,
    [PLACE_OBJECT2]  = true,
    [REMOVE_OBJECT2] = true,
    [PLACE_OBJECT3]  = true,
}

-- What a PlaceObject2 or 3 has, by the bits of its first byte of flags. The last bit, 0x80, is for
-- clip actions: they come after everything else and are not read.
local IS_MOVE        = 0x01
local HAS_CHARACTER  = 0x02
local HAS_MATRIX     = 0x04
local HAS_COLOR      = 0x08
local HAS_RATIO      = 0x10
local HAS_NAME       = 0x20
local HAS_CLIP_DEPTH = 0x40

-- The second byte of flags, only in PlaceObject3.
local HAS_FILTERS    = 0x01
local HAS_BLEND      = 0x02
local HAS_CACHE      = 0x04
local HAS_CLASS_NAME = 0x08
local HAS_IMAGE      = 0x10
local HAS_VISIBLE    = 0x20

-- Blend modes by their number (0 and 1 are both normal).
Ops.BLEND = {
    [0]  = "normal",
    [1]  = "normal",
    [2]  = "layer",
    [3]  = "multiply",
    [4]  = "screen",
    [5]  = "lighten",
    [6]  = "darken",
    [7]  = "difference",
    [8]  = "add",
    [9]  = "subtract",
    [10] = "invert",
    [11] = "alpha",
    [12] = "erase",
    [13] = "overlay",
    [14] = "hardlight",
}

local band = bit.band

local parsePlace, parsePlace3, hasClassName

-- The operation of a tag of Ops.TAGS, whose data starts at the reader:
--   { kind = "remove", depth }
--   { kind = "place", depth, move, id, matrix, colorTransform, ratio, name,
--     clipDepth, filters, blend, visible }
-- where what the tag does not say is nil.
function Ops.parse(reader, tagType)
    if tagType == REMOVE_OBJECT2 then
        return { kind = "remove", depth = reader:u16() }
    end
    if tagType == REMOVE_OBJECT then
        reader:u16() -- character id
        return { kind = "remove", depth = reader:u16() }
    end
    if tagType == PLACE_OBJECT then
        local id, depth = reader:u16(), reader:u16()
        return { kind = "place", depth = depth, id = id, matrix = reader:matrix() }
    end
    return parsePlace(reader, tagType)
end

function parsePlace(reader, tagType)
    local flags = reader:u8()
    local moreFlags = 0 -- the second byte
    if tagType == PLACE_OBJECT3 then
        moreFlags = reader:u8()
    end

    local op = { kind = "place", depth = reader:u16(), move = band(flags, IS_MOVE) ~= 0 }
    if hasClassName(flags, moreFlags) then
        reader:string() -- not used: nothing is placed by the name of its class
    end

    -- the fields that both versions share, in the order of the file
    if band(flags, HAS_CHARACTER) ~= 0 then
        op.id = reader:u16()
    end
    if band(flags, HAS_MATRIX) ~= 0 then
        op.matrix = reader:matrix()
    end
    if band(flags, HAS_COLOR) ~= 0 then
        op.colorTransform = reader:cxform()
    end
    if band(flags, HAS_RATIO) ~= 0 then
        op.ratio = reader:u16() / 65535
    end
    if band(flags, HAS_NAME) ~= 0 then
        op.name = reader:string()
    end
    if band(flags, HAS_CLIP_DEPTH) ~= 0 then
        op.clipDepth = reader:u16()
    end

    parsePlace3(reader, moreFlags, op)
    return op
end

-- The fields only PlaceObject3 has. In the other version `flags` is 0: there is nothing to read.
function parsePlace3(reader, flags, op)
    if band(flags, HAS_FILTERS) ~= 0 then
        op.filters = SwfFilters.read(reader)
    end
    if band(flags, HAS_BLEND) ~= 0 then
        op.blend = Ops.BLEND[reader:u8()] or "normal"
    end
    if band(flags, HAS_CACHE) ~= 0 then
        reader:u8() -- cache as bitmap
    end
    if band(flags, HAS_VISIBLE) ~= 0 then
        op.visible = reader:u8() ~= 0
    end
end

-- An image is placed by the name of its class as well, when the tag has a character.
function hasClassName(flags, moreFlags)
    if band(moreFlags, HAS_CLASS_NAME) ~= 0 then
        return true
    end
    return band(moreFlags, HAS_IMAGE) ~= 0 and band(flags, HAS_CHARACTER) ~= 0
end

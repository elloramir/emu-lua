-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Buttons (DefineButton2): what each of its four states shows. The actions are not read: files with
-- ActionScript 3 have none.
-- Reference: SWF File Format Specification 19, chapter 12, "Buttons"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
SwfButton = {}

-- The states, by their place in what SwfButton.read gives. HIT is what takes the pointer.
SwfButton.UP, SwfButton.OVER, SwfButton.DOWN, SwfButton.HIT = 1, 2, 3, 4

local STATES = 4

-- Bits of the flags of a record. The first four are one for each of the states above, in order.
local HAS_FILTERS = 0x10
local HAS_BLEND   = 0x20

local band = bit.band

local readRecord, addToStates

-- { [state] = placements }, the placements as Timeline:displayList gives them. `reader` is at the
-- start of the tag.
function SwfButton.read(reader)
    reader:u16() -- id
    reader:u8() -- whether it tracks the mouse as a menu
    reader:u16() -- where the actions are
    local button = {}
    for state = 1, STATES do
        button[state] = {}
    end

    -- the records, up to one with no flags
    local flags = reader:u8()
    while flags ~= 0 do
        local placement = readRecord(reader, flags)
        addToStates(button, placement, flags)
        flags = reader:u8()
    end

    -- they are drawn from the lowest depth up
    for state = 1, STATES do
        table.sort(button[state], Timeline.byDepth)
    end
    return button
end

function readRecord(reader, flags)
    local placement = { born = 1, id = reader:u16(), depth = reader:u16() }
    placement.matrix = reader:matrix()
    placement.colorTransform = reader:cxform()
    if band(flags, HAS_FILTERS) ~= 0 then
        placement.filters = SwfFilters.read(reader)
    end
    if band(flags, HAS_BLEND) ~= 0 then
        placement.blend = Ops.BLEND[reader:u8()] or "normal"
    end
    return placement
end

-- One record can be in many states.
function addToStates(button, placement, flags)
    for state = 1, STATES do
        if band(flags, 2 ^ (state - 1)) ~= 0 then
            table.insert(button[state], placement)
        end
    end
end

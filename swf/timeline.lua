-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A SWF timeline: frames made of place, move and remove operations over depths (swf/ops.lua).
-- It has no playhead (MovieClip owns it): it answers what stands at each depth in a given frame.
-- Built by swf/tags.lua, which can leave the operations of a frame to be read when first shown.
-- Reference: SWF File Format Specification 19, chapter 3, "The Display List"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
Timeline = Object:extend()

-- What an operation that moves an object can change; anything it leaves out stays as it was.
local MOVABLE = {
    "matrix", "colorTransform", "clipDepth", "blend", "filters", "visible", "ratio",
}
local NOTHING = {}

local replayFrame, applyOperation, movedPlacement, newPlacement

-- `source` answers frameOps(frame) for the frames added without a list of operations.
function Timeline:new(source)
    self.source = source
    self.frames = {}
    self.labels = {} -- label -> frame number
    self.cache = {} -- frame number -> display list
end

-- `list` holds the operations; when nil they are at bytes `from` to `to` of the source.
function Timeline:addFrame(list, label, from, to)
    self.frames[#self.frames + 1] = { ops = list, from = from, to = to }
    if label then
        self.labels[label] = #self.frames
    end
end

-- The placements of a frame, from back to front:
--   { depth, born, id, matrix, colorTransform, name, clipDepth, blend, filters, visible, ratio }
-- `born` is the frame that put the object there: it is another object when that changes.
-- A frame only says what changed since the one before: those up to it are replayed and kept.
function Timeline:displayList(frame)
    frame = math.max(1, math.min(frame, #self.frames))
    local cached = self.cache[frame]
    if cached then
        return cached
    end

    -- start from the closest earlier frame already known
    local known = frame - 1
    while known > 0 and not self.cache[known] do
        known = known - 1
    end
    local placements = {} -- depth -> placement
    for _, placement in ipairs(self.cache[known] or NOTHING) do
        placements[placement.depth] = placement
    end

    -- replay what is missing
    for i = known + 1, frame do
        self.cache[i] = replayFrame(self, placements, i)
    end
    return self.cache[frame]
end

-- The order placements are drawn in, for table.sort.
function Timeline.byDepth(a, b)
    return a.depth < b.depth
end

-- Applies a frame to `placements` and answers them as a list sorted by depth.
function replayFrame(timeline, placements, number)
    local frame = timeline.frames[number]
    for _, op in ipairs(frame.ops or timeline.source:frameOps(frame)) do
        applyOperation(placements, op, number)
    end

    local list = {}
    for _, placement in pairs(placements) do
        list[#list + 1] = placement
    end
    table.sort(list, Timeline.byDepth)
    return list
end

function applyOperation(placements, op, number)
    local current = placements[op.depth]
    if op.kind == "remove" then
        placements[op.depth] = nil
    elseif op.move and current and not op.id then
        placements[op.depth] = movedPlacement(current, op)
    else
        placements[op.depth] = newPlacement(current, op, number)
    end
end

-- The same object somewhere else. Always a copy: earlier frames in the cache still hold `current`.
function movedPlacement(current, op)
    local moved = {}
    for key, value in pairs(current) do
        moved[key] = value
    end
    for _, key in ipairs(MOVABLE) do
        if op[key] ~= nil then
            moved[key] = op[key]
        end
    end
    return moved
end

-- Another object at the depth. With the move flag it replaces the one there and takes its looks,
-- except name, mask depth and visibility, which start over.
function newPlacement(current, op, number)
    local inherited = op.move and current or NOTHING
    return {
        depth          = op.depth,
        born           = number,
        id             = op.id or (current and current.id),
        matrix         = op.matrix or inherited.matrix,
        colorTransform = op.colorTransform or inherited.colorTransform,
        name           = op.name,
        clipDepth      = op.clipDepth,
        blend          = op.blend or inherited.blend,
        filters        = op.filters or inherited.filters,
        visible        = op.visible,
        ratio          = op.ratio or inherited.ratio,
    }
end

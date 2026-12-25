-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The records that draw an outline (a SHAPE of the format): style changes, straight edges and
-- curves, read one at a time. The reader starts at the size of the style indices.
--
-- Points are absolute and in pixels. A straight edge has its control point half-way, so that in a
-- morph it can pair with a curve.
-- Reference: SWF File Format Specification 19, chapter 6, "Shape structures"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
ShapeRecords = Object:extend()

-- what a style change record has; all of them off is the end of the outline
local HAS_MOVE   = 0x01
local HAS_FILL0  = 0x02
local HAS_FILL1  = 0x04
local HAS_LINE   = 0x08
local HAS_STYLES = 0x10

-- the file stores the number of bits of a distance less 2
local MIN_EDGE_BITS = 2

local band = bit.band

local readStyleChange, readStraightEdge, readCurve

function ShapeRecords:new(reader)
    self.reader = reader
    self.x, self.y = 0, 0   -- where the last record ended
    self.cx, self.cy = 0, 0 -- control point of the last edge

    -- the last style change: indices are nil for what it leaves as it is
    self.fill0, self.fill1, self.line = nil, nil, nil
    self.hasMoved, self.hasNewStyles = false, false

    self:readIndexSizes()
end

-- Call it again after reading the styles that follow a record with `hasNewStyles`.
function ShapeRecords:readIndexSizes()
    self.fillBits, self.lineBits = self.reader:bits(4), self.reader:bits(4)
end

-- Reads a record into the fields above. Answers "style", "line" or "curve"; nil at the end.
function ShapeRecords:next()
    local reader = self.reader
    if not reader:flag() then
        return readStyleChange(self, reader)
    end
    if reader:flag() then
        return readStraightEdge(self, reader)
    end
    return readCurve(self, reader)
end

function readStyleChange(records, reader)
    local flags = reader:bits(5)
    if flags == 0 then
        return nil
    end

    -- forget the last style change
    records.fill0, records.fill1, records.line = nil, nil, nil
    records.hasMoved = band(flags, HAS_MOVE) ~= 0
    records.hasNewStyles = band(flags, HAS_STYLES) ~= 0

    -- read what the flags announce, in the order of the file
    if records.hasMoved then
        local n = reader:bits(5)
        records.x, records.y = reader:distance(n), reader:distance(n)
    end
    if band(flags, HAS_FILL0) ~= 0 then
        records.fill0 = reader:bits(records.fillBits)
    end
    if band(flags, HAS_FILL1) ~= 0 then
        records.fill1 = reader:bits(records.fillBits)
    end
    if band(flags, HAS_LINE) ~= 0 then
        records.line = reader:bits(records.lineBits)
    end
    return "style"
end

function readStraightEdge(records, reader)
    local n = reader:bits(4) + MIN_EDGE_BITS
    local x, y = records.x, records.y
    local endX, endY = x, y

    -- a general line has both distances; the others say which one they have
    local isGeneral = reader:flag()
    if isGeneral then
        endX, endY = x + reader:distance(n), y + reader:distance(n)
    elseif reader:flag() then
        endY = y + reader:distance(n)
    else
        endX = x + reader:distance(n)
    end

    records.cx, records.cy = (x + endX) / 2, (y + endY) / 2
    records.x, records.y = endX, endY
    return "line"
end

-- The control point counts from the pen, and the end from the control point.
function readCurve(records, reader)
    local n = reader:bits(4) + MIN_EDGE_BITS
    local cx, cy = records.x + reader:distance(n), records.y + reader:distance(n)
    records.cx, records.cy = cx, cy
    records.x, records.y = cx + reader:distance(n), cy + reader:distance(n)
    return "curve"
end

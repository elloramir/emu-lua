-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Places rectangles on a square page in shelves: a rectangle goes on the first shelf that fits it
-- without being much taller, or opens a new shelf under the last one. Good for what PaintAtlas
-- holds: many gradient ramps of the same height, and a few bitmaps.
ShelfPacker = Object:extend()

local SLACK = 1.5 -- a shelf can be this many times taller than what it takes

function ShelfPacker:new(size)
    self.size = size
    self.shelves = {}
    self.top = 0 -- where the next shelf goes
end

-- The corner of a free spot of w by h, or nil when the page is full.
function ShelfPacker:place(w, h)
    local size = self.size
    if w > size or h > size then
        return nil
    end

    -- the end of a shelf
    for _, shelf in ipairs(self.shelves) do
        local isGoodHeight = shelf.height >= h and shelf.height <= h * SLACK
        if isGoodHeight and shelf.x + w <= size then
            local x = shelf.x
            shelf.x = shelf.x + w
            return x, shelf.y
        end
    end

    -- a new shelf
    if self.top + h > size then
        return nil
    end
    local shelf = { y = self.top, height = h, x = w }
    self.shelves[#self.shelves + 1] = shelf
    self.top = self.top + h
    return 0, shelf.y
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A node that draws a shape, a morph shape or a static text of a file.
-- Reference: https://github.com/ruffle-rs/ruffle/blob/master/core/src/display_object/graphic.rs
GraphicShape = DisplayObject:extend()

GraphicShape.kind = "shape"

function GraphicShape:new(movie, id, ratio)
    GraphicShape.super.new(self, movie, id)
    self.character = id -- `id` is the shape that is drawn: see setRatio
    self:setRatio(ratio)
end

-- A morph shape is a different shape at each ratio (from 0 to 1, nil for what is not one).
function GraphicShape:setRatio(ratio)
    self.id = self.file:drawnId(self.character, ratio)
    self:changed()
end

function GraphicShape:contentBounds()
    local box = self.file:shapeBounds(self.id)
    if not box then
        return nil
    end
    return box[1], box[2], box[3], box[4]
end

function GraphicShape:contains(x, y)
    if not GraphicShape.super.contains(self, x, y) then
        return false
    end
    local geometry = Renderer.shared().geometry:get(self.file, self.id)
    if geometry == nil then
        return true -- not made yet: its box will do
    end
    return geometry and Triangles.contains(geometry, x, y) or false
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Shows what is under the mouse: a box around the object, its class and its name.
mod.title = "Inspect"

local COLOR = { 0.3, 1, 0.5 }

local onDraw

function onDraw()
    local object = Game.underMouse()
    if not object or object == Game.stage() then
        return
    end
    local box = object:getBounds(Game.stage())
    local class, name = Game.classOf(object), AVMValues.text(object.name)
    local text = ("%s  %s  (%.0f, %.0f)"):format(class, name, object.x, object.y)

    love.graphics.setColor(COLOR)
    love.graphics.rectangle("line", box.x, box.y, box.width, box.height)
    love.graphics.print(text, box.x, math.max(0, box.y - 16))
end

mod:on("draw", onDraw)

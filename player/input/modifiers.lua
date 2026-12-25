-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The keys that are held to change what the others and the mouse do: shift, control and alt. The
-- one on the left and the one on the right are the same for the scripts.
Modifiers = {}

function Modifiers.isShift()
    return love.keyboard.isDown("lshift", "rshift")
end

-- Adds to `fields`, those of a KeyboardEvent or a MouseEvent, which ones are held. Answers it.
function Modifiers.addTo(fields)
    fields.shiftKey = Modifiers.isShift()
    fields.ctrlKey = love.keyboard.isDown("lctrl", "rctrl")
    fields.altKey = love.keyboard.isDown("lalt", "ralt")
    return fields
end

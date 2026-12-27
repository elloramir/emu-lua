-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The keys that are held to change what the others and the mouse do: shift, control and alt. The
-- one on the left and the one on the right are the same for the scripts.
Modifiers = {}

local IS_MAC = ffi.os == "OSX" -- where Command is what control is for the others

function Modifiers.isShift()
    return Window.isDown("lshift", "rshift")
end

-- Adds to `fields`, those of a KeyboardEvent or a MouseEvent, which ones are held. Answers it.
function Modifiers.addTo(fields)
    fields.shiftKey = Modifiers.isShift()
    fields.ctrlKey = Window.isDown("lctrl", "rctrl") or (IS_MAC and Window.isDown("lgui", "rgui"))
    fields.altKey = Window.isDown("lalt", "ralt")
    return fields
end

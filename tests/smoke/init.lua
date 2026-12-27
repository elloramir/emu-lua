-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The plugin that tests/smoke/run.sh puts in a player, to see that it opens: it lets some frames
-- go, asks for the picture of the window, and ends the program.
local FRAMES = 60

-- in data/
local PICTURE = "smoke.png"

local frame = 0

local onUpdate, savePicture

function onUpdate()
    frame = frame + 1
    if frame == FRAMES then
        Window.capture(savePicture)
    end
end

function savePicture(pixels)
    assert(Files.write(PICTURE, pixels:toPng()))
    print(Bridge.Capabilities.statics.version .. ", " .. jit.arch)
    System.quit()
end

plugin:on("update", onUpdate)

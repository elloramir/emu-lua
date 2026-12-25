-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.system.System: the memory, the clipboard and the way out of the program.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/system/System.html
local NULL = AVMValues.NULL

local statics, staticGetters = { useCodePage = false }, {}

-- The collector of Lua goes at its own pace: a whole turn asked for by a script would hold a frame.
function statics.gc()
end

function statics.pauseForGCIfCollectionImminent()
end

function statics.disposeXML()
end

function statics.setClipboard(_, text)
    love.system.setClipboardText(text)
end

function statics.exit()
    love.event.quit()
end

-- In bytes. What the pictures take on the GPU is not in it.
function staticGetters.totalMemory()
    return collectgarbage("count") * 1024
end

staticGetters.totalMemoryNumber = staticGetters.totalMemory
staticGetters.privateMemory = staticGetters.totalMemory

function staticGetters.freeMemory()
    return 0
end

function staticGetters.ime()
    return NULL
end

Bridge.System = {
    statics = statics,
    staticGetters = staticGetters,
}

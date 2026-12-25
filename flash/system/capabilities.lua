-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.system.Capabilities: what the player says it is and can do. Movies look at the version to
-- choose what they use, so it is the one of the last player of Adobe for Linux.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/system/Capabilities.html
local VERSION = "LNX 32,0,0,465"
local SERVER_STRING = "V=LNX%2032%2C0%2C0%2C465" -- the version again, as a query

local staticGetters = {}

function staticGetters.screenResolutionX()
    return (love.window.getDesktopDimensions())
end

function staticGetters.screenResolutionY()
    local _, height = love.window.getDesktopDimensions()
    return height
end

Bridge.Capabilities = {
    staticGetters = staticGetters,
    statics = {
        version = VERSION, serverString = SERVER_STRING, manufacturer = "Adobe Linux",
        playerType = "StandAlone", isDebugger = false, isEmbeddedInAcrobat = false,

        os = "Linux", language = "en", cpuArchitecture = "x86",
        supports32BitProcesses = true, supports64BitProcesses = true,

        screenDPI = 96, screenColor = "color", pixelAspectRatio = 1, touchscreenType = "none",

        hasAudio = true, hasMP3 = true, hasStreamingAudio = true, hasStreamingVideo = true,
        hasEmbeddedVideo = true, maxLevelIDC = "5.1", hasIME = false, hasAccessibility = false,
        hasPrinting = false, avHardwareDisable = true, localFileReadDisable = true,
    },
}

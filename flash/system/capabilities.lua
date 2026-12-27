-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.system.Capabilities: what the player says it is and can do. Movies look at the version to
-- choose what they use, so it is the one of the last player of Adobe for the system it runs on.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/system/Capabilities.html
local SYSTEMS = {
    Linux = { code = "LNX", manufacturer = "Adobe Linux", os = "Linux" },
    Windows = { code = "WIN", manufacturer = "Adobe Windows", os = "Windows 10" },
    OSX = { code = "MAC", manufacturer = "Adobe Macintosh", os = "Mac OS 10.15.7" },
}
local system = SYSTEMS[ffi.os] or SYSTEMS.Linux

local staticGetters = {}

function staticGetters.screenResolutionX()
    return (Window.desktopSize())
end

function staticGetters.screenResolutionY()
    local _, height = Window.desktopSize()
    return height
end

Bridge.Capabilities = {
    staticGetters = staticGetters,
    statics = {
        version = system.code .. " 32,0,0,465",
        serverString = "V=" .. system.code .. "%2032%2C0%2C0%2C465", -- the version, as a query
        manufacturer = system.manufacturer,
        playerType = "StandAlone", isDebugger = false, isEmbeddedInAcrobat = false,

        os = system.os, language = "en", cpuArchitecture = "x86",
        supports32BitProcesses = true, supports64BitProcesses = true,

        screenDPI = 96, screenColor = "color", pixelAspectRatio = 1, touchscreenType = "none",

        hasAudio = true, hasMP3 = true, hasStreamingAudio = true, hasStreamingVideo = true,
        hasEmbeddedVideo = true, maxLevelIDC = "5.1", hasIME = false, hasAccessibility = false,
        hasPrinting = false, avHardwareDisable = true, localFileReadDisable = true,
    },
}

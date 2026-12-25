-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What the machine, the page or Flash would have and this player does not. The classes are here
-- for the scripts that ask first, or that only name them: what they say is that there is nothing.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/system/IME.html
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/external/ExternalInterface.html
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/accessibility/Accessibility.html
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/ui/Multitouch.html
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/ui/GameInput.html
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/utils/Proxy.html
local NULL = AVMValues.NULL

local ime = { enabled = false, conversionMode = "UNKNOWN" }
local externalInterface = { available = false, marshallExceptions = false, objectID = NULL }
local accessibility = { active = false }
local gameInput = { numDevices = 0, isSupported = false }

function ime.setCompositionString()
end

-- Null is what a page with no such function answers.
function externalInterface.call()
    return NULL
end

function externalInterface.addCallback()
end

function accessibility.updateProperties()
end

function gameInput.getDeviceAt()
    return NULL
end

-- flash.display: a shape that changes into another is drawn, but its object is a Shape.
Bridge.MorphShape = {}

-- flash.system: an input method editor, to write in Chinese, Japanese or Korean.
Bridge.IME = { statics = ime }

-- flash.external: the JavaScript of a page.
Bridge.ExternalInterface = { statics = externalInterface }

-- flash.accessibility: a screen reader.
Bridge.Accessibility = { statics = accessibility }
Bridge.AccessibilityProperties = {
    slots = {
        name = { "String", "" }, description = { "String", "" }, shortcut = { "String", "" },
        silent = { "Boolean", false }, forceSimple = { "Boolean", false },
        noAutoLabeling = { "Boolean", false },
    },
}
Bridge.AccessibilityImplementation = {
    slots = { errno = { "uint", 0 }, stub = { "Boolean", false } },
}

-- flash.ui: touch screens and game pads.
Bridge.Multitouch = {
    statics = {
        supportsTouchEvents = false, supportsGestureEvents = false, inputMode = "none",
        maxTouchPoints = 0,
    },
}
Bridge.GameInput = { statics = gameInput }
Bridge.GameInputDevice = {}
Bridge.GameInputControl = {}

-- flash.net: it can be named and listened to, but not used.
Bridge.URLStream = {}

-- flash.media: how a Sound is loaded. It always waits for the whole file, whatever this says.
Bridge.SoundLoaderContext = {
    slots = { bufferTime = { "Number", 1000 }, checkPolicyFile = { "Boolean", false } },
}

-- flash.utils: only to be extended. The methods of flash_proxy that a class overrides are not
-- called.
Bridge.Proxy = {}

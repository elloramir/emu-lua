-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The API of Flash in one page: the classes and functions of the packages flash.*, and what each
-- class extends. The code of a class is in the file of the same name (flash.display.Sprite is
-- flash/display/sprite.lua), which ends by leaving here what it has:
--   Bridge.Sprite = { methods = methods, getters = getters, ... }
-- What would be a file with a line or two is in a table with others like it:
--   constants(...)   flash/constants.lua
--   functions(...)   functions.lua, in the folder of the package
--   the kinds of Event and of BitmapFilter   flash/events/types.lua and flash/filters/types.lua
--   what is not supported   flash/unsupported.lua: it has a heading in each package below
-- The errors of flash.errors are not here: the machine throws them itself (avm/classes/error.lua).
--
-- The fields are those of AVMClass.define, without the package, the name, the superclass and the
-- interfaces, which are said below. A function of a package is left in the same way:
--   function Bridge.getTimer()
--
-- This file is loaded before all of them, and flash/init.lua calls Bridge.connect() after the last.
-- Only then the classes exist: a file that needs one keeps its package, which is filled later:
--   local geom = AVMNatives.package("flash.geom")   -- and then geom.Point, inside a function
--
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/package-detail.html
Bridge = {}

local connected = { Object = AVMNatives.Object } -- name -> its class; true for a function

local class, interface, constants, functions, take, classOf, checkForgotten

-- class(package, name, superclass, interfaces...): a class comes after the ones it names. Without
-- a superclass, it extends Object.
function Bridge.connect()
    -- flash.events: the kinds of Event are in flash/events/types.lua
    interface("flash.events", "IEventDispatcher")
    class("flash.events", "EventDispatcher", "Object", "IEventDispatcher")
    class("flash.events", "Event")
    class("flash.events", "MouseEvent", "Event")
    class("flash.events", "TouchEvent", "Event")
    class("flash.events", "KeyboardEvent", "Event")
    class("flash.events", "FocusEvent", "Event")
    class("flash.events", "GameInputEvent", "Event")
    class("flash.events", "ContextMenuEvent", "Event")
    class("flash.events", "TextEvent", "Event")
    class("flash.events", "IMEEvent", "TextEvent")
    class("flash.events", "DataEvent", "TextEvent")
    class("flash.events", "ErrorEvent", "TextEvent")
    class("flash.events", "IOErrorEvent", "ErrorEvent")
    class("flash.events", "SecurityErrorEvent", "ErrorEvent")
    class("flash.events", "AsyncErrorEvent", "ErrorEvent")
    class("flash.events", "UncaughtErrorEvent", "ErrorEvent")
    class("flash.events", "ProgressEvent", "Event")
    class("flash.events", "HTTPStatusEvent", "Event")
    class("flash.events", "NetStatusEvent", "Event")
    class("flash.events", "SyncEvent", "Event")
    class("flash.events", "TimerEvent", "Event")
    class("flash.events", "StatusEvent", "Event")
    class("flash.events", "FullScreenEvent", "Event")
    constants("flash.events", "EventPhase")

    -- flash.utils
    interface("flash.utils", "IDataInput")
    interface("flash.utils", "IDataOutput")
    interface("flash.utils", "IExternalizable")
    class("flash.utils", "ByteArray")
    class("flash.utils", "Dictionary")
    class("flash.utils", "Timer", "EventDispatcher")
    constants("flash.utils", "CompressionAlgorithm", "Endian")
    functions("flash.utils", "getTimer", "setTimeout", "setInterval", "clearTimeout",
        "clearInterval", "escapeMultiByte", "unescapeMultiByte", "getDefinitionByName",
        "getQualifiedClassName", "getQualifiedSuperclassName", "describeType")
    -- in flash/unsupported.lua
    class("flash.utils", "Proxy")

    -- flash.system
    class("flash.system", "ApplicationDomain")
    class("flash.system", "SecurityDomain")
    class("flash.system", "LoaderContext")
    class("flash.system", "Security")
    class("flash.system", "System")
    class("flash.system", "Capabilities")
    constants("flash.system", "IMEConversionMode", "TouchscreenType")
    -- in flash/unsupported.lua
    class("flash.system", "IME", "EventDispatcher")

    -- flash.geom
    class("flash.geom", "Point")
    class("flash.geom", "Rectangle")
    class("flash.geom", "Matrix")
    class("flash.geom", "Vector3D")
    class("flash.geom", "ColorTransform")
    class("flash.geom", "PerspectiveProjection")
    class("flash.geom", "Transform")

    -- flash.filters: those that extend BitmapFilter are in flash/filters/types.lua
    class("flash.filters", "BitmapFilter")
    class("flash.filters", "GlowFilter", "BitmapFilter")
    class("flash.filters", "DropShadowFilter", "BitmapFilter")
    class("flash.filters", "BlurFilter", "BitmapFilter")
    class("flash.filters", "BevelFilter", "BitmapFilter")
    class("flash.filters", "ColorMatrixFilter", "BitmapFilter")
    constants("flash.filters", "BitmapFilterQuality", "BitmapFilterType")

    -- flash.display: what is on the screen
    interface("flash.display", "IBitmapDrawable")
    class("flash.display", "DisplayObject", "EventDispatcher", "IBitmapDrawable")
    class("flash.display", "Shape", "DisplayObject")
    class("flash.display", "Bitmap", "DisplayObject")
    class("flash.display", "InteractiveObject", "DisplayObject")
    class("flash.display", "SimpleButton", "InteractiveObject")
    class("flash.display", "DisplayObjectContainer", "InteractiveObject")
    class("flash.display", "Sprite", "DisplayObjectContainer")
    class("flash.display", "MovieClip", "Sprite")
    class("flash.display", "Loader", "DisplayObjectContainer")
    class("flash.display", "Stage", "DisplayObjectContainer")

    -- flash.display: what those are made of
    class("flash.display", "Graphics")
    class("flash.display", "BitmapData", "Object", "IBitmapDrawable")
    class("flash.display", "FrameLabel", "EventDispatcher")
    class("flash.display", "Scene")
    class("flash.display", "LoaderInfo", "EventDispatcher")
    constants("flash.display", "ActionScriptVersion", "BitmapDataChannel", "BlendMode", "CapsStyle",
        "GradientType", "GraphicsPathCommand", "InterpolationMethod", "JointStyle",
        "LineScaleMode", "PixelSnapping", "SpreadMethod", "StageAlign", "StageDisplayState",
        "StageQuality", "StageScaleMode", "SWFVersion")
    -- in flash/unsupported.lua
    class("flash.display", "MorphShape", "DisplayObject")

    -- flash.text
    class("flash.text", "Font")
    class("flash.text", "TextFormat")
    class("flash.text", "StyleSheet", "EventDispatcher")
    class("flash.text", "TextField", "InteractiveObject")
    class("flash.text", "StaticText", "DisplayObject")
    class("flash.text", "TextLineMetrics")
    constants("flash.text", "AntiAliasType", "FontStyle", "FontType", "GridFitType",
        "TextFieldAutoSize", "TextFieldType", "TextFormatAlign")

    -- flash.media
    class("flash.media", "SoundTransform")
    class("flash.media", "SoundChannel", "EventDispatcher")
    class("flash.media", "SoundMixer")
    class("flash.media", "Sound", "EventDispatcher")
    -- in flash/unsupported.lua
    class("flash.media", "SoundLoaderContext")

    -- flash.net
    class("flash.net", "URLRequest")
    class("flash.net", "URLRequestHeader")
    class("flash.net", "URLVariables")
    class("flash.net", "URLLoader", "EventDispatcher")
    class("flash.net", "Socket", "EventDispatcher")
    class("flash.net", "SharedObject", "EventDispatcher")
    constants("flash.net", "ObjectEncoding", "SharedObjectFlushStatus", "URLLoaderDataFormat",
        "URLRequestMethod")
    functions("flash.net", "navigateToURL", "sendToURL", "registerClassAlias", "getClassByAlias")
    -- in flash/unsupported.lua
    class("flash.net", "URLStream", "EventDispatcher")

    -- flash.xml
    class("flash.xml", "XMLNode")
    class("flash.xml", "XMLDocument", "XMLNode")
    constants("flash.xml", "XMLNodeType")

    -- flash.ui
    class("flash.ui", "Keyboard")
    class("flash.ui", "Mouse")
    class("flash.ui", "ContextMenu", "EventDispatcher")
    class("flash.ui", "ContextMenuItem", "EventDispatcher")
    constants("flash.ui", "MouseCursor", "MultitouchInputMode")
    -- in flash/unsupported.lua
    class("flash.ui", "Multitouch")
    class("flash.ui", "GameInput", "EventDispatcher")
    class("flash.ui", "GameInputDevice", "EventDispatcher")
    class("flash.ui", "GameInputControl", "EventDispatcher")

    -- flash.external and flash.accessibility, all in flash/unsupported.lua
    class("flash.external", "ExternalInterface")
    class("flash.accessibility", "Accessibility")
    class("flash.accessibility", "AccessibilityProperties")
    class("flash.accessibility", "AccessibilityImplementation")

    checkForgotten()
end

function class(uri, name, super, ...)
    local spec = take(name)
    spec.name, spec.uri = name, uri
    spec.super = classOf(super or "Object", name)
    spec.interfaces = {}
    for i, interfaceName in ipairs({ ... }) do
        spec.interfaces[i] = classOf(interfaceName, name)
    end
    connected[name] = AVMNatives.define(spec)
end

-- It has no file: there is nothing in it but the name, for `is` and for the classes of a script.
function interface(uri, name)
    connected[name] = AVMNatives.define({ name = name, uri = uri, super = false })
end

-- Classes with nothing but names of things: flash/constants.lua, and GraphicsPathCommand, which is
-- with the Graphics that reads the same numbers.
function constants(uri, ...)
    for _, name in ipairs({ ... }) do
        class(uri, name)
    end
end

function functions(uri, ...)
    local package = AVMNatives.package(uri)
    for _, name in ipairs({ ... }) do
        package[name] = take(name)
        connected[name] = true
    end
end

-- What a file left here under `name`. No name is in two packages, or this table would need them.
function take(name)
    if connected[name] then
        error("flash/bridge.lua has two lines for " .. name, 0)
    end
    local left = Bridge[name]
    if not left then
        error("flash/bridge.lua has a line for " .. name .. ", but no file set Bridge." .. name
            .. ": is it in flash/init.lua?", 0)
    end
    return left
end

function classOf(name, user)
    local found = connected[name]
    if not found then
        error("flash/bridge.lua: the line of " .. name .. " must come before that of " .. user,
            0)
    end
    return found
end

function checkForgotten()
    for name in pairs(Bridge) do
        if not connected[name] and name ~= "connect" then
            error("a file set Bridge." .. name .. ", which has no line in flash/bridge.lua", 0)
        end
    end
end

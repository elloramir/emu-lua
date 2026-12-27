-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The classes that only have names of things: one table for each package, class -> its constants.

-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/events/package-detail.html
local EVENTS = {
    EventPhase = { CAPTURING_PHASE = 1, AT_TARGET = 2, BUBBLING_PHASE = 3 },
}

-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/utils/package-detail.html
local UTILS = {
    -- of a ByteArray; Endian is of a Socket too
    CompressionAlgorithm = { DEFLATE = "deflate", ZLIB = "zlib", LZMA = "lzma" },
    Endian = { BIG_ENDIAN = "bigEndian", LITTLE_ENDIAN = "littleEndian" },
}

-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/system/package-detail.html
local SYSTEM = {
    -- of Capabilities
    TouchscreenType = { FINGER = "finger", NONE = "none", STYLUS = "stylus" },

    -- of IME
    IMEConversionMode = {
        ALPHANUMERIC_FULL = "ALPHANUMERIC_FULL", ALPHANUMERIC_HALF = "ALPHANUMERIC_HALF",
        CHINESE = "CHINESE", JAPANESE_HIRAGANA = "JAPANESE_HIRAGANA", KOREAN = "KOREAN",
        UNKNOWN = "UNKNOWN",
    },
}

-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/filters/package-detail.html
local FILTERS = {
    BitmapFilterQuality = { LOW = 1, MEDIUM = 2, HIGH = 3 },
    BitmapFilterType = { INNER = "inner", OUTER = "outer", FULL = "full" },
}

-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/package-detail.html
local DISPLAY = {
    BlendMode = {
        ADD = "add", ALPHA = "alpha", DARKEN = "darken", DIFFERENCE = "difference",
        ERASE = "erase", HARDLIGHT = "hardlight", INVERT = "invert", LAYER = "layer",
        LIGHTEN = "lighten", MULTIPLY = "multiply", NORMAL = "normal", OVERLAY = "overlay",
        SCREEN = "screen", SHADER = "shader", SUBTRACT = "subtract",
    },

    -- of the stage
    StageScaleMode = {
        EXACT_FIT = "exactFit", NO_BORDER = "noBorder", NO_SCALE = "noScale",
        SHOW_ALL = "showAll",
    },
    StageAlign = {
        TOP = "T", BOTTOM = "B", LEFT = "L", RIGHT = "R", TOP_LEFT = "TL", TOP_RIGHT = "TR",
        BOTTOM_LEFT = "BL", BOTTOM_RIGHT = "BR",
    },
    StageQuality = { LOW = "low", MEDIUM = "medium", HIGH = "high", BEST = "best" },
    StageDisplayState = {
        FULL_SCREEN = "fullScreen", FULL_SCREEN_INTERACTIVE = "fullScreenInteractive",
        NORMAL = "normal",
    },

    -- of Graphics
    LineScaleMode = {
        NORMAL = "normal", NONE = "none", HORIZONTAL = "horizontal", VERTICAL = "vertical",
    },
    CapsStyle = { NONE = "none", ROUND = "round", SQUARE = "square" },
    JointStyle = { BEVEL = "bevel", MITER = "miter", ROUND = "round" },
    GradientType = { LINEAR = "linear", RADIAL = "radial" },
    SpreadMethod = { PAD = "pad", REFLECT = "reflect", REPEAT = "repeat" },
    InterpolationMethod = { RGB = "rgb", LINEAR_RGB = "linearRGB" },

    -- of Bitmap and BitmapData
    PixelSnapping = { NEVER = "never", ALWAYS = "always", AUTO = "auto" },
    BitmapDataChannel = { RED = 1, GREEN = 2, BLUE = 4, ALPHA = 8 },

    -- of LoaderInfo
    ActionScriptVersion = { ACTIONSCRIPT2 = 2, ACTIONSCRIPT3 = 3 },
    SWFVersion = { FLASH10 = 10, FLASH11 = 11 },
}

-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/text/package-detail.html
local TEXT = {
    TextFormatAlign = {
        LEFT = "left", CENTER = "center", RIGHT = "right", JUSTIFY = "justify", START = "start",
        END = "end",
    },

    -- of a TextField
    TextFieldAutoSize = { NONE = "none", LEFT = "left", CENTER = "center", RIGHT = "right" },
    TextFieldType = { INPUT = "input", DYNAMIC = "dynamic" },
    AntiAliasType = { NORMAL = "normal", ADVANCED = "advanced" },
    GridFitType = { NONE = "none", PIXEL = "pixel", SUBPIXEL = "subpixel" },

    -- of a Font
    FontType = { EMBEDDED = "embedded", DEVICE = "device", EMBEDDED_CFF = "embeddedCFF" },
    FontStyle = {
        REGULAR = "regular", BOLD = "bold", ITALIC = "italic", BOLD_ITALIC = "boldItalic",
    },
}

-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/net/package-detail.html
local NET = {
    -- of a URLRequest and of a URLLoader
    URLRequestMethod = {
        GET = "GET", POST = "POST", PUT = "PUT", DELETE = "DELETE", HEAD = "HEAD",
    },
    URLLoaderDataFormat = { TEXT = "text", BINARY = "binary", VARIABLES = "variables" },

    -- of a SharedObject
    SharedObjectFlushStatus = { FLUSHED = "flushed", PENDING = "pending" },

    -- of all that writes objects
    ObjectEncoding = { AMF0 = 0, AMF3 = 3, DEFAULT = 3 },
}

-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/ui/package-detail.html
local UI = {
    -- of Mouse.cursor
    MouseCursor = {
        ARROW = "arrow", AUTO = "auto", BUTTON = "button", HAND = "hand", IBEAM = "ibeam",
    },

    -- of Multitouch.inputMode
    MultitouchInputMode = { NONE = "none", GESTURE = "gesture", TOUCH_POINT = "touchPoint" },
}

-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/xml/XMLNodeType.html
local XML_PACKAGE = {
    XMLNodeType = { ELEMENT_NODE = 1, TEXT_NODE = 3 },
}

for _, package in ipairs({ EVENTS, UTILS, SYSTEM, FILTERS, DISPLAY, TEXT, NET, UI, XML_PACKAGE }) do
    for name, values in pairs(package) do
        Bridge[name] = { statics = values }
    end
end

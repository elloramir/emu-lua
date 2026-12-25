-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.text.Font: only its names. The fonts are those of the files (player/text/fontbook.lua), and
-- a script can not list them.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/text/Font.html
local methods, statics = {}, {}

function methods.hasGlyphs()
    return true
end

-- The FontBook has the fonts of a file without being told.
function statics.registerFont()
end

function statics.enumerateFonts()
    return AVMArray.empty()
end

Bridge.Font = {
    slots = {
        fontName = { "String", "" },
        fontStyle = { "String", "regular" },
        fontType = { "String", "embedded" },
    },
    methods = methods,
    statics = statics,
}

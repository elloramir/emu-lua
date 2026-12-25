-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- DefineEditText: the text fields of a file, that a script fills and a player can write in.
-- Reference: SWF File Format Specification 19, chapter 10, tag "DefineEditText"
-- (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
SwfEditText = {}

-- The two bytes of flags, from the first bit of the first. The last one, 0x0001, not read, asks for
-- the glyphs of the file instead of a font of the system.
local HAS_TEXT       = 0x8000
local WORD_WRAP      = 0x4000
local MULTILINE      = 0x2000
local PASSWORD       = 0x1000
local READ_ONLY      = 0x0800
local HAS_COLOR      = 0x0400
local HAS_MAX_LENGTH = 0x0200
local HAS_FONT       = 0x0100
local HAS_FONT_CLASS = 0x0080
local AUTO_SIZE      = 0x0040
local HAS_LAYOUT     = 0x0020
local NO_SELECT      = 0x0010
local HAS_BORDER     = 0x0008
local IS_HTML        = 0x0002

local ALIGNS = { [0] = "left", [1] = "right", [2] = "center", [3] = "justify" }

local band = bit.band

local readFlags, readFont, readColor, readLayout

-- What the field starts with; what the tag does not say is nil. `reader` is at the start of the
-- tag. Distances are in pixels, and the color is 0xRRGGBB.
function SwfEditText.read(reader)
    reader:u16() -- id
    local edit = { bounds = reader:rect() }
    local flags = reader:u8() * 256 + reader:u8()

    readFlags(edit, flags)

    -- the rest is only there when its flag is on, in this order
    readFont(edit, reader, flags)
    if band(flags, HAS_COLOR) ~= 0 then
        edit.color = readColor(reader)
    end
    if band(flags, HAS_MAX_LENGTH) ~= 0 then
        edit.maxChars = reader:u16()
    end
    if band(flags, HAS_LAYOUT) ~= 0 then
        readLayout(edit, reader)
    end
    reader:string() -- name of a variable, of older files
    if band(flags, HAS_TEXT) ~= 0 then
        edit.text = reader:string()
    end
    return edit
end

function readFlags(edit, flags)
    edit.isWrapped = band(flags, WORD_WRAP) ~= 0
    edit.isMultiline = band(flags, MULTILINE) ~= 0
    edit.isPassword = band(flags, PASSWORD) ~= 0
    edit.isInput = band(flags, READ_ONLY) == 0
    edit.isSelectable = band(flags, NO_SELECT) == 0
    edit.hasBorder = band(flags, HAS_BORDER) ~= 0
    edit.isHtml = band(flags, IS_HTML) ~= 0
    edit.isAutoSized = band(flags, AUTO_SIZE) ~= 0
end

-- The font comes by its id in the file or by the name of its class, and either has a size.
function readFont(edit, reader, flags)
    if band(flags, HAS_FONT) ~= 0 then
        edit.fontId = reader:u16()
    end
    if band(flags, HAS_FONT_CLASS) ~= 0 then
        reader:string() -- not used: no font is found by the name of its class
    end
    if band(flags, HAS_FONT + HAS_FONT_CLASS) ~= 0 then
        edit.size = reader:u16() / Reader.TWIPS
    end
end

function readColor(reader)
    local r, g, b = reader:u8(), reader:u8(), reader:u8()
    reader:u8() -- alpha: fields have none
    return r * 65536 + g * 256 + b
end

function readLayout(edit, reader)
    edit.align = ALIGNS[reader:u8()] or "left"
    edit.leftMargin = reader:u16() / Reader.TWIPS
    edit.rightMargin = reader:u16() / Reader.TWIPS
    edit.indent = reader:s16() / Reader.TWIPS -- the specification says UI16, but -10 is common
    edit.leading = reader:s16() / Reader.TWIPS
end

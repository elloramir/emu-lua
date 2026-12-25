-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.text.TextFormat: how letters look. A script has it as an object, and a letter as a plain
-- table with the same fields, which many letters share (see player/text/textlayout.lua). In the
-- object, null is a field that says nothing: giving it to a text leaves that as it is.
--
-- Here are the class, and what makes one of those tables from the other.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/text/TextFormat.html
TextFormat = {}

TextFormat.DEFAULT_FONT = "Times New Roman"

local NULL = AVMValues.NULL

local FIELDS = {
    "font", "size", "color", "bold", "italic", "underline", "align", "leftMargin", "rightMargin",
    "indent", "leading", "letterSpacing", "blockIndent", "bullet", "url", "target", "kerning",
    "tabStops",
}

-- The arguments of the constructor.
local ARGUMENTS = {
    "font", "size", "color", "bold", "italic", "underline", "url", "target", "align",
    "leftMargin", "rightMargin", "indent", "leading",
}

local text = AVMNatives.package("flash.text")

local slots = {}
for _, field in ipairs(FIELDS) do
    slots[field] = { nil, NULL }
end

local init

-- The table that Flash writes with when nothing says otherwise.
function TextFormat.plain()
    return {
        font = TextFormat.DEFAULT_FONT, size = 12, color = 0, bold = false, italic = false,
        underline = false, align = "left", leftMargin = 0, rightMargin = 0, indent = 0,
        leading = 0, letterSpacing = 0, blockIndent = 0, bullet = false,
    }
end

-- A copy of a table with other values in some fields: the letters share the old one.
function TextFormat.withChanges(plain, changes)
    local new = {}
    for key, value in pairs(plain) do
        new[key] = value
    end
    for key, value in pairs(changes) do
        new[key] = value
    end
    -- another font has its own style
    if changes.font then
        new.bold = changes.bold or false
        new.italic = changes.italic or false
    end
    new.face = nil -- it was found by the old name and style, see TextLayout
    return new
end

-- An object that says all of a table.
function TextFormat.of(plain)
    local format = AVMClass.construct(text.TextFormat)
    for _, field in ipairs(FIELDS) do
        if plain[field] ~= nil then
            format[field] = plain[field]
        end
    end
    return format
end

-- The fields of an object that a script filled: what withChanges takes.
function TextFormat.changes(format)
    local changes = {}
    for _, field in ipairs(FIELDS) do
        local value = format[field]
        if value ~= nil and value ~= NULL then
            changes[field] = value
        end
    end
    return changes
end

function init(this, ...)
    for i = 1, select("#", ...) do
        local value = select(i, ...)
        if value == nil then
            value = NULL
        end
        this[ARGUMENTS[i]] = value
    end
end

Bridge.TextFormat = { slots = slots, init = init }

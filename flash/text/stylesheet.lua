-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.text.StyleSheet: how the tags and classes of an HTML text look. It has two tables, by name
-- in lowercase, as "p" or ".title":
--   __styles    the fields of a format that each style changes, what HtmlText.parse reads
--   __objects   what the script gave, or an object made from the CSS
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/text/StyleSheet.html
local rawget, rawset = rawget, rawset

local NULL = AVMValues.NULL
local text = AVMValues.text

-- CSS property, as a script writes it -> the field of a format, and the one of `readers` for it.
local PROPERTIES = {
    color          = { "color", "color" },
    fontFamily     = { "font", "font" },
    fontSize       = { "size", "length" },
    fontWeight     = { "bold", "bold" },
    fontStyle      = { "italic", "italic" },
    textDecoration = { "underline", "underline" },
    textAlign      = { "align", "word" },
    marginLeft     = { "leftMargin", "length" },
    marginRight    = { "rightMargin", "length" },
    textIndent     = { "indent", "length" },
    leading        = { "leading", "length" },
    letterSpacing  = { "letterSpacing", "length" },
}

local methods = {}
local readers = {} -- name -> function(text): the value in a format, nil when it can not be read

local allocate, styleOf, trim

-- A null `object` takes the style out.
function methods.setStyle(sheet, name, object)
    local styles, objects = rawget(sheet, "__styles"), rawget(sheet, "__objects")
    name = text(name):lower()
    if object == nil or object == NULL then
        styles[name], objects[name] = nil, nil
        return
    end
    styles[name], objects[name] = styleOf(object), object
end

function methods.getStyle(this, name)
    return rawget(this, "__objects")[text(name):lower()] or NULL
end

-- `css` is as in "p, .title { font-size: 12px; color: #FF0000 }". What it does not say stays.
function methods.parseCSS(this, css)
    css = text(css):gsub("/%*.-%*/", "")
    for selectors, body in css:gmatch("([^{}]+){([^}]*)}") do
        local object = AVMClass.construct(AVMNatives.Object)
        for property, value in body:gmatch("([%w%-]+)%s*:%s*([^;]+)") do
            -- font-size -> fontSize
            property = property:lower():gsub("%-(%a)", string.upper)
            object[property] = trim(value)
        end
        for selector in selectors:gmatch("[^,]+") do
            methods.setStyle(this, trim(selector), object)
        end
    end
end

function methods.clear(this)
    local styles, objects = rawget(this, "__styles"), rawget(this, "__objects")
    for name in pairs(objects) do
        styles[name], objects[name] = nil, nil
    end
end

-- "#FF0000"
function readers.color(value)
    local digits = value:match("#(%x+)")
    return digits and tonumber(digits, 16) % 2 ^ 24
end

-- The first one of "Arial, 'Times New Roman'", without quotes.
function readers.font(value)
    return (value:match("^[^,]*"):gsub("[\"']", ""))
end

-- "12", "12px" or "12pt"
function readers.length(value)
    return tonumber((value:gsub("p[xt]%s*$", "")))
end

function readers.bold(value)
    return value == "bold"
end

function readers.italic(value)
    return value == "italic"
end

function readers.underline(value)
    return value == "underline"
end

function readers.word(value)
    return value
end

function allocate(this)
    rawset(this, "__styles", {})
    rawset(this, "__objects", {})
end

-- { fontSize = "12px" } -> { size = 12 }
function styleOf(object)
    local style = {}
    for property, rule in pairs(PROPERTIES) do
        local value = object[property]
        if value ~= nil and value ~= NULL then
            local field, reader = rule[1], readers[rule[2]]
            style[field] = reader(trim(text(value)))
        end
    end
    return style
end

function trim(value)
    return value:match("^%s*(.-)%s*$")
end

Bridge.StyleSheet = {
    allocate = allocate,
    methods = methods,
}

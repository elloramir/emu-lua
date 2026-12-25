-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The small HTML of the text fields: from it to characters with formats (see
-- player/text/textlayout.lua) and back.
-- References: `htmlText` of
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/text/TextField.html and
-- https://github.com/ruffle-rs/ruffle/blob/master/core/src/html/text_format.rs
HtmlText = {}

local LINE_FEED, RETURN = 10, 13

local ENTITIES = {
    lt = "<", gt = ">", amp = "&", quot = '"', apos = "'", nbsp = "\194\160",
}

local openers = {} -- tag -> function(format, attributes) that changes the format inside it

local readTag, openTag, closeTag, readAttributes, decode, entity, append, breakLine
local sizeOf, colorOf, withStyle, runTags, escape, hex

-- `base` is the format of what no tag speaks of, and `styles` name -> what a StyleSheet says of a
-- class or tag. Answers codes and formats.
function HtmlText.parse(html, base, isMultiline, styles)
    local out = {
        codes = {}, formats = {},
        format = base, -- the one in use
        open = {}, -- { tag, format }, the inner ones last: what was in use before each open tag
        isMultiline = isMultiline,
        styles = styles,
        endsInBreak = false, -- the last character came from the end of a paragraph or a <br>
    }

    -- a text and the tag after it, each time
    local at, size = 1, #html
    while at <= size do
        local from = html:find("<", at, true)
        append(out, decode(html:sub(at, (from or size + 1) - 1)))
        local to = from and html:find(">", from, true)
        if not to then
            break
        end
        readTag(out, html:sub(from + 1, to - 1))
        at = to + 1
    end

    -- the break that ends the last paragraph is not text
    if out.endsInBreak then
        out.codes[#out.codes] = nil
        out.formats[#out.formats] = nil
    end
    return out.codes, out.formats
end

-- The HTML that says the same.
function HtmlText.write(codes, formats)
    local parts = {}
    local count, first = #codes, 1
    while first <= count do
        -- a paragraph, up to its break
        local last = first
        while last <= count and codes[last] ~= RETURN and codes[last] ~= LINE_FEED do
            last = last + 1
        end
        local align = formats[first].align or "left"
        parts[#parts + 1] = '<P ALIGN="' .. align:upper() .. '">'

        -- and the runs of the same format in it
        local from = first
        while from < last do
            local format, to = formats[from], from
            while to + 1 < last and formats[to + 1] == format do
                to = to + 1
            end
            parts[#parts + 1] = runTags(format, escape(HtmlText.textOf(codes, from, to)))
            from = to + 1
        end
        parts[#parts + 1] = "</P>"
        first = last + 1
    end
    return table.concat(parts)
end

-- The code points of a text. Bytes that are no UTF-8 count one by one.
function HtmlText.codesOf(text)
    local codes, count = {}, 0
    if utf8.len(text) then
        for _, code in utf8.codes(text) do
            count = count + 1
            codes[count] = code
        end
        return codes
    end
    for i = 1, #text do
        codes[i] = text:byte(i)
    end
    return codes
end

-- The characters `first` to `last` of a list of code points, as UTF-8.
function HtmlText.textOf(codes, first, last)
    local parts = {}
    for i = first, last do
        parts[#parts + 1] = utf8.char(codes[i])
    end
    return table.concat(parts)
end

-- What each tag does. The formats are read by player/text/textlayout.lua.

function openers.p(format, attributes)
    if attributes.align then
        format.align = attributes.align:lower()
    end
end

function openers.font(format, attributes)
    if attributes.face then
        -- a font has its own style, and only the tags <b> and <i> go over it
        format.font = attributes.face
        format.bold, format.italic = format.isTagBold or false, format.isTagItalic or false
    end
    if attributes.size then
        format.size = sizeOf(attributes.size, format.size)
    end
    if attributes.color then
        format.color = colorOf(attributes.color) or format.color
    end
    if attributes.letterspacing then
        format.letterSpacing = tonumber(attributes.letterspacing) or 0
    end
end

function openers.b(format)
    format.bold, format.isTagBold = true, true
end

function openers.i(format)
    format.italic, format.isTagItalic = true, true
end

function openers.u(format)
    format.underline = true
end

function openers.a(format, attributes)
    format.url = attributes.href
end

function openers.li(format)
    format.bullet = true
end

function openers.textformat(format, attributes)
    format.leftMargin = tonumber(attributes.leftmargin) or format.leftMargin
    format.rightMargin = tonumber(attributes.rightmargin) or format.rightMargin
    format.indent = tonumber(attributes.indent) or format.indent
    format.blockIndent = tonumber(attributes.blockindent) or format.blockIndent
    format.leading = tonumber(attributes.leading) or format.leading
end

-- Only what a StyleSheet says of it.
function openers.span()
end

openers.ul = openers.span
openers.body = openers.span
openers.html = openers.span

-- `text` is what is between "<" and ">".
function readTag(out, text)
    local slash, tag, rest = text:match("^%s*(/?)%s*([%w_:]+)(.*)$")
    if not tag then
        return
    end
    tag = tag:lower()
    if tag == "br" then
        breakLine(out, out.format)
    elseif slash == "/" then
        closeTag(out, tag)
    elseif openers[tag] and not rest:find("/%s*$") then
        openTag(out, tag, readAttributes(rest))
    end
end

function openTag(out, tag, attributes)
    local open = out.open
    open[#open + 1] = { tag = tag, format = out.format }

    -- another table: the characters before the tag have the old one
    local format = TextFormat.withChanges(out.format, {})
    local styles = out.styles
    if styles then
        withStyle(format, styles[tag])
        withStyle(format, attributes.class and styles["." .. attributes.class:lower()])
    end
    openers[tag](format, attributes)
    out.format = format
end

-- Back to what was in use before the last tag of that name, closing what was left open inside it.
function closeTag(out, tag)
    local open = out.open
    local at = #open
    while at > 0 and open[at].tag ~= tag do
        at = at - 1
    end
    if at == 0 then
        return
    end

    local inside = out.format
    out.format = open[at].format
    for i = #open, at, -1 do
        open[i] = nil
    end
    if tag == "p" or tag == "li" then
        breakLine(out, inside)
    end
end

-- ' align="center" size=12' -> { align = "center", size = "12" }.
function readAttributes(text)
    local attributes = {}
    for name, quoteMark, rest in text:gmatch("([%w_:]+)%s*=%s*([\"'])(.-)%2") do
        attributes[name:lower()] = decode(rest)
    end
    for name, value in text:gmatch("([%w_:]+)%s*=%s*([^\"'%s>]+)") do
        attributes[name:lower()] = attributes[name:lower()] or value
    end
    return attributes
end

-- The text with its entities as the characters they stand for.
function decode(text)
    if not text:find("&", 1, true) then
        return text
    end
    return (text:gsub("&(#?%w+);", entity))
end

-- "amp", "#38" or "#x26" -> "&".
function entity(name)
    local digits = name:match("^#(%d+)$")
    if digits then
        return utf8.char(tonumber(digits))
    end
    local hexDigits = name:match("^#[xX](%x+)$")
    if hexDigits then
        return utf8.char(tonumber(hexDigits, 16))
    end
    return ENTITIES[name] -- nil leaves it as it is
end

-- Adds a text with the format in use.
function append(out, text)
    if text == "" then
        return
    end
    local codes, formats, format = out.codes, out.formats, out.format
    for _, code in ipairs(HtmlText.codesOf(text)) do
        if code == LINE_FEED or code == RETURN then
            breakLine(out, format)
        else
            codes[#codes + 1] = code
            formats[#formats + 1] = format
            out.endsInBreak = false
        end
    end
end

-- A field of one line has no breaks.
function breakLine(out, format)
    if out.isMultiline then
        out.codes[#out.codes + 1] = RETURN
        out.formats[#out.formats + 1] = format
        out.endsInBreak = true
    end
end

-- "12", or "+2" and "-2" from the current one.
function sizeOf(text, current)
    local sign, digits = text:match("^%s*([+-]?)(%d+%.?%d*)")
    if not digits then
        return current
    end
    local size = tonumber(digits)
    if sign == "+" then
        size = current + size
    elseif sign == "-" then
        size = current - size
    end
    return math.max(1, size)
end

-- "#FF8800" -> 0xFF8800, nil for what is not a color.
function colorOf(text)
    local digits = text:match("^#(%x+)") or text:match("^0[xX](%x+)")
    return digits and tonumber(digits, 16) % 2 ^ 24
end

function withStyle(format, style)
    for key, value in pairs(style or {}) do
        format[key] = value
    end
end

-- `inside`, already escaped, in the tags that give it its format.
function runTags(format, inside)
    if format.underline then
        inside = "<U>" .. inside .. "</U>"
    end
    if format.italic then
        inside = "<I>" .. inside .. "</I>"
    end
    if format.bold then
        inside = "<B>" .. inside .. "</B>"
    end
    if format.url and format.url ~= "" then
        inside = '<A HREF="' .. format.url .. '" TARGET="">' .. inside .. "</A>"
    end
    local face = format.font or TextFormat.DEFAULT_FONT
    local size = AVMValues.text(format.size)
    local spacing = AVMValues.text(format.letterSpacing or 0)
    return '<FONT FACE="' .. face .. '" SIZE="' .. size .. '" COLOR="' .. hex(format.color)
        .. '" LETTERSPACING="' .. spacing .. '" KERNING="0">' .. inside .. "</FONT>"
end

function escape(text)
    return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

function hex(color)
    return ("#%06X"):format(color or 0)
end

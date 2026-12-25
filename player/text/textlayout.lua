-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Breaks a text in lines and places its letters, as TextField does: a gutter of two pixels all
-- around, paragraphs with margins and alignment, and lines as tall as their tallest letter.
--
-- `codes` are the characters (code points) from 1, and `formats` the format of each one: a table
-- { font, size, color, bold, italic, underline, align, leftMargin, rightMargin, indent,
-- blockIndent, leading, letterSpacing, bullet, url }, with the sizes in pixels. The FontFace for it
-- is looked for once and kept in it, in `face`: who copies a format to change it leaves that out.
--
-- The result has:
--   lines    each has the characters `first` to `last` (the break itself included), and `format`,
--            the one of its paragraph. `y` is its top, and `height` the sum of `ascent`, `descent`
--            and `leading`. `startX` is where its text starts and `width` how wide it is; `shift`
--            is how far the alignment moved it, and `x` where it starts after that. With
--            `hasBullet`, a bullet goes before it
--   places   the x of each character, before the shift of its line
--   codes, formats   what it was made from
--   width, height   of the text without the gutters
-- Reference: https://github.com/ruffle-rs/ruffle/blob/master/core/src/html/layout.rs
TextLayout = {}

TextLayout.GUTTER = 2 -- pixels

local BULLET_INDENT = 36 -- pixels
local ROUNDING = 0.01 -- pixels a word can be too wide for the room and still fit
local LINE_FEED, RETURN, SPACE, TAB, DASH = 10, 13, 32, 9, 45

local breakParagraph, addLine, alignLine, isBreak

-- `options` is { width, isWrapped, isSized, fallback }: the room for the text with its gutters, and
-- the format of an empty text. Without `isWrapped` a line is only as wide as it needs, and with
-- `isSized` the field takes the size of the text.
function TextLayout.make(codes, formats, options)
    local layout = {
        lines = {}, places = {}, width = 0, height = 0,
        room = options.width - 2 * TextLayout.GUTTER,
        options = options, codes = codes, formats = formats, y = 0,
    }

    -- a paragraph for each break, and one for the text after the last, even with nothing in it
    local count, first = #codes, 1
    for i = 1, count do
        if isBreak(codes[i]) then
            breakParagraph(layout, first, i)
            first = i + 1
        end
    end
    breakParagraph(layout, first, count)

    -- the widest line says where the others align to when the field takes the size of the text
    local room = layout.room
    if not options.isWrapped and options.isSized then
        room = layout.width
    end
    for _, line in ipairs(layout.lines) do
        alignLine(line, room)
    end
    local last = layout.lines[#layout.lines]
    layout.height = last.y + last.ascent + last.descent
    return layout
end

-- Where character `index` starts, without the gutter; the end of the text for the one after it.
function TextLayout.placeOf(layout, index)
    local number = TextLayout.lineOf(layout, index)
    local line = layout.lines[number]
    local x = layout.places[index]
    if not x or index > line.last then
        x = line.startX + line.width
        if line.last < line.first then
            x = line.startX
        end
    end
    return x + line.shift, line.y, line, number
end

-- The number of the line character `index` is in.
function TextLayout.lineOf(layout, index)
    local lines = layout.lines
    for i = #lines, 1, -1 do
        if index >= lines[i].first then
            return i
        end
    end
    return 1
end

-- The place between two characters closest to x, y: the index of the one after it.
function TextLayout.indexAt(layout, x, y)
    local lines = layout.lines
    local line = lines[#lines]
    for _, candidate in ipairs(lines) do
        if y < candidate.y + candidate.height then
            line = candidate
            break
        end
    end
    for i = line.first, line.last do
        local code = layout.codes[i]
        if isBreak(code) then
            return i
        end
        local advance = TextLayout.advanceOf(code, layout.formats[i])
        if x < layout.places[i] + line.shift + advance / 2 then
            return i
        end
    end
    return line.last + 1
end

-- The width of a character with a format.
function TextLayout.advanceOf(code, format)
    local glyph = TextLayout.faceOf(format):glyph(code)
    local width = format.letterSpacing or 0
    if glyph then
        width = width + glyph.advance * format.size
    end
    return width
end

-- The font of a format, looked for once.
function TextLayout.faceOf(format)
    local face = format.face
    if not face then
        face = FontBook.find(format.font, format.bold, format.italic)
        format.face = face
    end
    return face
end

-- Adds the lines of the characters `first` to `last`, the last one a break or the end of the text.
function breakParagraph(layout, first, last)
    local codes, formats = layout.codes, layout.formats
    local format = formats[first] or formats[first - 1] or layout.options.fallback
    local start = (format.leftMargin or 0) + (format.blockIndent or 0)
    if format.bullet then
        start = start + BULLET_INDENT
    end
    local room = layout.room - (format.rightMargin or 0)
    local isWrapped = layout.options.isWrapped

    -- the line being filled: its first character, where it starts, and how far it goes
    local lineFirst = first
    local x = start + (format.indent or 0)
    local lineStart = x
    local breakAt, breakX = nil, nil -- the last place it can be cut, and how far the text was
    local i = first
    while i <= last do
        local code = codes[i]
        local advance = isBreak(code) and 0 or TextLayout.advanceOf(code, formats[i])
        local isTooWide = x + advance > room + ROUNDING and code ~= SPACE
        if isWrapped and isTooWide and i > lineFirst then
            -- at the last space, or here when the word alone is wider than the line
            local cut = breakAt or i
            addLine(layout, lineFirst, cut - 1, lineStart, breakX or x, format)
            lineFirst, i = cut, cut
            x, lineStart = start, start
            breakAt, breakX = nil, nil
        else
            layout.places[i] = x
            x = x + advance
            if code == SPACE or code == TAB or code == DASH then
                breakAt, breakX = i + 1, x
            end
            i = i + 1
        end
    end
    addLine(layout, lineFirst, last, lineStart, x, format)
end

-- `startX` and `endX` are how far its text goes, and `format` is the one of the paragraph.
function addLine(layout, first, last, startX, endX, format)
    -- as tall as its tallest letter; an empty one, as what is before it
    local formats = layout.formats
    local ascent, descent, leading = 0, 0, format.leading or 0
    for i = first, math.max(first, last) do
        local own = formats[i] or (i > 1 and formats[i - 1]) or layout.options.fallback
        local face = TextLayout.faceOf(own)
        ascent = math.max(ascent, face.ascent * own.size)
        descent = math.max(descent, face.descent * own.size)
    end

    -- the spaces a wrapped line ends in take no room
    local ink = last
    while layout.options.isWrapped and ink > first and layout.codes[ink] == SPACE do
        endX = layout.places[ink]
        ink = ink - 1
    end

    local lines = layout.lines
    lines[#lines + 1] = {
        first = first, last = last, startX = startX, width = endX - startX, x = 0,
        y = layout.y, ascent = ascent, descent = descent, leading = leading,
        height = ascent + descent + leading, format = format,
        hasBullet = format.bullet and first <= last,
    }
    layout.y = layout.y + ascent + descent + leading
    layout.width = math.max(layout.width, endX)
end

-- Moves a line to the side its paragraph is aligned to, in `room` pixels. ("justify" is not done.)
function alignLine(line, room)
    local align, rightMargin = line.format.align, line.format.rightMargin or 0
    local free = room - rightMargin - line.startX - line.width
    local shift = 0
    if align == "center" then
        shift = free / 2
    elseif align == "right" then
        shift = free
    end
    -- a line that does not fit starts at the left, to be read from there
    shift = math.max(0, shift)
    line.x = line.startX + shift
    line.shift = shift
end

function isBreak(code)
    return code == LINE_FEED or code == RETURN
end

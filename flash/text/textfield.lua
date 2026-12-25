-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.text.TextField: a text, how each letter of it looks, and what of it shows. First the node,
-- which player/input/textediting.lua writes in, and then what a script does with it. Scripts count
-- characters from 0 and the node from 1; both count lines from 1.
--
-- The lines (player/text/textlayout.lua) and the triangles (player/text/textmesh.lua) are made when
-- they are asked for: a script changes the text and the size of a field many times before it is
-- seen.
-- References: "DefineEditText" in chapter 10 of
-- https://open-flash.github.io/mirrors/swf-spec-19.pdf,
-- https://github.com/ruffle-rs/ruffle/blob/master/core/src/display_object/edit_text.rs and
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/text/TextField.html
TextField = DisplayObject:extend()

TextField.kind = "text"

local rawget, rawset = rawget, rawset

local NULL = AVMValues.NULL
local toText = AVMValues.text

local package = AVMNatives.package("flash.text")

local GUTTER = TextLayout.GUTTER
local ASTERISK = 42 -- the character a password shows
local DEFAULT_SIZE = 100 -- pixels, both sides
local ROUNDING = 0.5 -- pixels a line can be out of the box and still count as whole
local BLACK, WHITE = 0x000000, 0xFFFFFF -- of the border and the background, unless told

-- The fields that change where the lines are, and not only what is seen of them (see setField).
local FIELDS_OF_LINES = { autoSize = true, isWrapped = true, isMultiline = true, isPassword = true }

local shownCodes, fitToText, formatOf

function TextField:new(movie, id)
    TextField.super.new(self, movie, id)
    self.codes = {} -- characters, from 1
    self.formats = {} -- the format of each one, see TextFormat.plain. A change makes another
    self.format = TextFormat.plain()
    self.x0, self.y0 = 0, 0 -- its box
    self.x1, self.y1 = DEFAULT_SIZE, DEFAULT_SIZE

    self.autoSize = "none"
    self.isWrapped = false
    self.isMultiline = false
    self.isInput = false
    self.isSelectable = true
    self.isPassword = false
    self.maxChars = 0 -- that can be typed, 0 for no limit
    self.restrict = nil -- the characters that can be typed, nil for all
    self.border = nil -- 0xRRGGBB, nil for none
    self.background = nil
    self.styles = nil -- see HtmlText.parse

    self.scrollLine = 1 -- the first line that shows
    self.scrollX = 0
    self.selectionFrom, self.selectionTo = 1, 1 -- between characters: before the one of that index
    self.isCaretShown = false
    self.isFocused = false

    self.layout = nil -- as TextLayout.make gives it, nil to make it again
    self.made = nil -- its geometry, false for none, nil to make it again

    local edit = id and movie and movie.file:editText(id)
    if edit then
        self:setUp(edit)
    end
end

-- Takes what the file says of it (swf/edittext.lua).
function TextField:setUp(edit)
    local box = edit.bounds
    self.x0, self.y0, self.x1, self.y1 = box[1], box[2], box[3], box[4]
    self.isWrapped = edit.isWrapped
    self.isMultiline = edit.isMultiline
    self.isInput = edit.isInput
    self.isSelectable = edit.isSelectable
    self.isPassword = edit.isPassword
    self.maxChars = edit.maxChars or 0
    if edit.hasBorder then
        self.border, self.background = BLACK, WHITE
    end

    local format = formatOf(edit, self.file)
    self.format = format
    if edit.text and edit.text ~= "" then
        if edit.isHtml then
            self:setHtml(edit.text)
        else
            self:setText(edit.text)
        end
        -- what is written later has the looks of what the file has in it
        if self.formats[1] then
            self.format = self.formats[1]
        end
    end
    if edit.isAutoSized then
        self.autoSize = format.align == "justify" and "left" or format.align
    end
end

-- All in the default format.
function TextField:setText(text)
    self:setCodes(HtmlText.codesOf(text), nil)
end

function TextField:setHtml(html)
    self:setCodes(HtmlText.parse(html, self.format, self.isMultiline, self.styles))
end

-- `codes` are the characters and `formats` the format of each: nil is the default one for all.
function TextField:setCodes(codes, formats)
    if not formats then
        formats = {}
        for i = 1, #codes do
            formats[i] = self.format
        end
    end
    self.codes, self.formats = codes, formats
    local last = #codes + 1
    self.selectionFrom = math.min(self.selectionFrom, last)
    self.selectionTo = math.min(self.selectionTo, last)
    self:reflow()
end

-- Puts `codes` in the place of the characters `first` to `last` - 1, looking as what was there.
function TextField:replace(first, last, codes)
    -- what comes in where nothing goes away looks as what is before it
    local before, after = self.formats[first - 1], self.formats[first]
    local format = before or after or self.format
    if last > first then
        format = after
    end

    local newCodes, newFormats = {}, {}
    for i = 1, first - 1 do
        newCodes[i], newFormats[i] = self.codes[i], self.formats[i]
    end
    for _, code in ipairs(codes) do
        newCodes[#newCodes + 1], newFormats[#newFormats + 1] = code, format
    end
    for i = last, #self.codes do
        newCodes[#newCodes + 1], newFormats[#newFormats + 1] = self.codes[i], self.formats[i]
    end
    self.codes, self.formats = newCodes, newFormats
    self:reflow()
end

-- The characters `first` to `last` as UTF-8, all of them without the two.
function TextField:text(first, last)
    return HtmlText.textOf(self.codes, first or 1, last or #self.codes)
end

-- Changes one of the fields that say how the text is laid out, scrolled, framed or edited, and
-- makes again only what depends on it.
function TextField:setField(field, value)
    self[field] = value
    if FIELDS_OF_LINES[field] then
        self:reflow()
    else
        self:repaint()
    end
end

-- Both ends are places between characters: see `selectionFrom`.
function TextField:select(from, to)
    self.selectionFrom, self.selectionTo = from, to
    self:repaint()
end

-- Changes the fields in `changes` of the format of the characters `first` to `last`.
function TextField:setFormat(changes, first, last)
    local changed = {} -- old format -> new one
    for i = first, math.min(last, #self.formats) do
        local old = self.formats[i]
        local new = changed[old]
        if not new then
            new = TextFormat.withChanges(old, changes)
            changed[old] = new
        end
        self.formats[i] = new
    end
    self:reflow()
end

-- The layout of the text, made again if it or the width changed.
function TextField:lines()
    if self.layout then
        return self.layout
    end
    local isSized = self.autoSize ~= "none"
    self.layout = TextLayout.make(shownCodes(self), self.formats, {
        width = self.x1 - self.x0,
        isWrapped = self.isWrapped,
        isSized = isSized,
        fallback = self.format,
    })
    if isSized then
        fitToText(self)
    end
    return self.layout
end

-- The text or its box changed.
function TextField:reflow()
    self.layout = nil
    self:repaint()
    self:changed()
end

-- What shows changed, and the lines are the same.
function TextField:repaint()
    self.made = nil
    self:redraw()
end

function TextField:contentBounds()
    if self.autoSize ~= "none" then
        self:lines()
    end
    return self.x0, self.y0, self.x1, self.y1
end

-- The width of a field is that of its box: the letters do not stretch.
function TextField:setWidth(value)
    if self.autoSize ~= "none" then
        self:lines()
    end
    local scale = self:scaleX()
    self.x1 = self.x0 + value / (scale ~= 0 and scale or 1)
    self:reflow()
end

function TextField:setHeight(value)
    local scale = self:scaleY()
    self.y1 = self.y0 + value / (scale ~= 0 and scale or 1)
    self:reflow()
end

-- The first line that shows when it is scrolled to the end, at least 1.
function TextField:maxScroll()
    local layout = self:lines()
    local room = self.y1 - self.y0 - 2 * GUTTER + ROUNDING
    local lines = layout.lines
    local bottom = layout.height
    if bottom <= room then
        return 1
    end
    for i = 1, #lines do
        if bottom - lines[i].y <= room then
            return i
        end
    end
    return #lines
end

-- Answers whether it moved.
function TextField:setScroll(line)
    line = math.max(1, math.min(math.floor(line), self:maxScroll()))
    if line ~= self.scrollLine then
        self.scrollLine = line
        self:repaint()
        return true
    end
    return false
end

-- The last line that shows whole.
function TextField:bottomLine()
    local lines = self:lines().lines
    local first = math.min(self.scrollLine, #lines)
    local room = self.y1 - self.y0 - 2 * GUTTER + ROUNDING
    local last = first
    for i = first, #lines do
        if lines[i].y + lines[i].height - lines[first].y <= room then
            last = i
        end
    end
    return last
end

-- The place between two characters closest to x, y of its own coordinates.
function TextField:indexAt(x, y)
    local layout = self:lines()
    local top = layout.lines[math.min(self.scrollLine, #layout.lines)].y
    return TextLayout.indexAt(layout, x - self.x0 - GUTTER + self.scrollX,
        y - self.y0 - GUTTER + top)
end

-- Moves the text sideways and by lines so that the caret shows.
function TextField:showCaret()
    local layout = self:lines()
    local x, _, _, number = TextLayout.placeOf(layout, self.selectionTo)

    -- sideways, only as far as it needs; back to the left it shows some of what is before
    local room = self.x1 - self.x0 - 2 * GUTTER
    if not self.isWrapped then
        if x - self.scrollX > room then
            self.scrollX = x - room
        elseif x < self.scrollX then
            self.scrollX = math.max(0, x - room / 4)
        end
        if layout.width <= room then
            self.scrollX = 0
        end
    end

    if number < self.scrollLine then
        self:setScroll(number)
    elseif number > self:bottomLine() then
        self:setScroll(self.scrollLine + number - self:bottomLine())
    end
    self:repaint()
end

-- The triangles, false for none.
function TextField:geometry(cache)
    if self.made == nil then
        self.made = cache:make(TextMesh.build(self))
    end
    return self.made
end

-- What is seen in the place of each character.
function shownCodes(field)
    if not field.isPassword then
        return field.codes
    end
    local codes = {}
    for i = 1, #field.codes do
        codes[i] = ASTERISK
    end
    return codes
end

-- The box takes the size of the text, growing from the side `autoSize` says.
function fitToText(field)
    local layout = field.layout
    if not field.isWrapped then
        local width = layout.width + 2 * GUTTER
        local old = field.x1 - field.x0
        if field.autoSize == "right" then
            field.x0 = field.x1 - width
        elseif field.autoSize == "center" then
            field.x0 = field.x0 + (old - width) / 2
            field.x1 = field.x0 + width
        else
            field.x1 = field.x0 + width
        end
    end
    field.y1 = field.y0 + layout.height + 2 * GUTTER
end

-- The default format of a field of `file`.
function formatOf(edit, file)
    local format = TextFormat.plain()
    if edit.fontId then
        local name, isBold, isItalic = FontBook.styleOf(file, edit.fontId)
        format.font, format.bold, format.italic = name or format.font, isBold, isItalic
    end
    format.size = edit.size or format.size
    format.color = edit.color or format.color
    format.align = edit.align or "left"
    format.leftMargin, format.rightMargin = edit.leftMargin or 0, edit.rightMargin or 0
    format.indent, format.leading = edit.indent or 0, edit.leading or 0
    return format
end

-- What the scripts see.

local methods, getters, setters = {}, {}, {}

local newNode, hasCharacter, lineAt, readField, writeField, setBoxColor

-- What it says.

function getters.text(this)
    return rawget(this, "__node"):text()
end

function setters.text(this, value)
    rawget(this, "__node"):setText(toText(value))
end

function getters.htmlText(this)
    local node = rawget(this, "__node")
    if #node.codes == 0 then
        return ""
    end
    return HtmlText.write(node.codes, node.formats)
end

function setters.htmlText(this, value)
    rawget(this, "__node"):setHtml(toText(value))
end

function getters.length(this)
    return #rawget(this, "__node").codes
end

function methods.appendText(this, value)
    local node = rawget(this, "__node")
    node:replace(#node.codes + 1, #node.codes + 1, HtmlText.codesOf(toText(value)))
end

-- Takes out the characters from `first` up to the one before `last`.
function methods.replaceText(this, first, last, value)
    rawget(this, "__node"):replace(first + 1, last + 1, HtmlText.codesOf(toText(value)))
end

function methods.replaceSelectedText(this, value)
    local node = rawget(this, "__node")
    node:replace(node.selectionFrom, node.selectionTo, HtmlText.codesOf(toText(value)))
end

-- How the letters look.

function getters.defaultTextFormat(this)
    return TextFormat.of(rawget(this, "__node").format)
end

-- For what is written from here on: what is already there stays as it looks.
function setters.defaultTextFormat(this, format)
    local node = rawget(this, "__node")
    node.format = TextFormat.withChanges(node.format, TextFormat.changes(format))
end

-- Of the character `first`, or of the first one without it. The second index that Flash takes is
-- ignored: there, a field that is not the same in the whole range is null.
function methods.getTextFormat(this, first)
    local node = rawget(this, "__node")
    first = first and first >= 0 and first + 1 or 1
    return TextFormat.of(node.formats[first] or node.format)
end

-- Without `last`, only the character `first`; without the two (or with -1), all of them.
function methods.setTextFormat(this, format, first, last)
    local node = rawget(this, "__node")
    first = first and first >= 0 and first + 1 or 1
    if not last or last < 0 then
        last = first > 1 and first or #node.codes
    end
    node:setFormat(TextFormat.changes(format), first, last)
end

function getters.textColor(this)
    return rawget(this, "__node").format.color
end

function setters.textColor(this, value)
    local node = rawget(this, "__node")
    node.format = TextFormat.withChanges(node.format, { color = value })
    node:setFormat({ color = value }, 1, #node.codes)
end

-- `__sheet` has the StyleSheet, and the node what HtmlText reads of it.
function getters.styleSheet(this)
    return rawget(this, "__sheet") or NULL
end

function setters.styleSheet(this, value)
    rawset(this, "__sheet", value)
    local styles = nil
    if value ~= NULL then
        styles = rawget(value, "__styles")
    end
    rawget(this, "__node").styles = styles
end

-- The box and its lines.

function getters.autoSize(this)
    return rawget(this, "__node").autoSize
end

function setters.autoSize(this, value)
    rawget(this, "__node"):setField("autoSize", value)
end

function getters.wordWrap(this)
    return readField(this, "isWrapped")
end

function setters.wordWrap(this, value)
    writeField(this, "isWrapped", value)
end

function getters.multiline(this)
    return readField(this, "isMultiline")
end

function setters.multiline(this, value)
    writeField(this, "isMultiline", value)
end

function getters.displayAsPassword(this)
    return readField(this, "isPassword")
end

function setters.displayAsPassword(this, value)
    writeField(this, "isPassword", value)
end

function getters.textWidth(this)
    return rawget(this, "__node"):lines().width
end

function getters.textHeight(this)
    return rawget(this, "__node"):lines().height
end

function getters.numLines(this)
    return #rawget(this, "__node"):lines().lines
end

function getters.scrollV(this)
    return rawget(this, "__node").scrollLine
end

function setters.scrollV(this, value)
    rawget(this, "__node"):setScroll(value)
end

function getters.maxScrollV(this)
    return rawget(this, "__node"):maxScroll()
end

function getters.bottomScrollV(this)
    return rawget(this, "__node"):bottomLine()
end

-- Lines and characters are counted from 0 by the scripts. One that is not there is an error for a
-- line, and -1 or null for a character.

function methods.getLineIndexOfChar(this, index)
    local node = rawget(this, "__node")
    if not hasCharacter(node, index) then
        return -1
    end
    return TextLayout.lineOf(node:lines(), index + 1) - 1
end

function methods.getLineOffset(this, number)
    return lineAt(this, number).first - 1
end

function methods.getLineLength(this, number)
    local line = lineAt(this, number)
    return line.last - line.first + 1
end

function methods.getLineText(this, number)
    local line = lineAt(this, number)
    return HtmlText.textOf(rawget(this, "__node").codes, line.first, line.last)
end

function methods.getLineMetrics(this, number)
    local line = lineAt(this, number)
    return AVMClass.construct(package.TextLineMetrics, GUTTER + line.x, line.width, line.height,
        line.ascent, line.descent, line.leading)
end

function methods.getCharBoundaries(this, index)
    local node = rawget(this, "__node")
    if not hasCharacter(node, index) then
        return NULL
    end
    local x, y, line = TextLayout.placeOf(node:lines(), index + 1)
    local width = TextLayout.advanceOf(node.codes[index + 1], node.formats[index + 1])
    x, y = GUTTER + x, GUTTER + y
    return Rectangle.of(x, y, x + width, y + line.height)
end

-- In pixels.
function getters.scrollH(this)
    return readField(this, "scrollX")
end

function setters.scrollH(this, value)
    writeField(this, "scrollX", value)
end

-- The node keeps the color of what is there and nil for what is not, so a color is lost when a
-- script writes it before it turns the border on.
function getters.border(this)
    return rawget(this, "__node").border ~= nil
end

function setters.border(this, value)
    rawget(this, "__node"):setField("border", value and BLACK or nil)
end

function setters.borderColor(this, value)
    setBoxColor(this, "border", value)
end

function getters.background(this)
    return rawget(this, "__node").background ~= nil
end

function setters.background(this, value)
    rawget(this, "__node"):setField("background", value and WHITE or nil)
end

function setters.backgroundColor(this, value)
    setBoxColor(this, "background", value)
end

-- What the user does with it: see player/input/.

function getters.type(this)
    return rawget(this, "__node").isInput and "input" or "dynamic"
end

function setters.type(this, value)
    rawget(this, "__node").isInput = value == "input"
end

function getters.selectable(this)
    return readField(this, "isSelectable")
end

function setters.selectable(this, value)
    writeField(this, "isSelectable", value)
end

-- 0 for no limit.
function getters.maxChars(this)
    return readField(this, "maxChars")
end

function setters.maxChars(this, value)
    writeField(this, "maxChars", value)
end

-- The characters that can be typed, as in "A-Z 0-9"; null for all.
function getters.restrict(this)
    return readField(this, "restrict")
end

function setters.restrict(this, value)
    writeField(this, "restrict", value)
end

function getters.selectionBeginIndex(this)
    local node = rawget(this, "__node")
    return math.min(node.selectionFrom, node.selectionTo) - 1
end

function getters.selectionEndIndex(this)
    local node = rawget(this, "__node")
    return math.max(node.selectionFrom, node.selectionTo) - 1
end

function getters.caretIndex(this)
    return rawget(this, "__node").selectionTo - 1
end

function methods.setSelection(this, first, last)
    rawget(this, "__node"):select(first + 1, last + 1)
end

function newNode()
    return TextField()
end

function hasCharacter(node, index)
    return index >= 0 and index < #node.codes
end

-- Line `number` of the layout, from 0.
function lineAt(field, number)
    local line = rawget(field, "__node"):lines().lines[number + 1]
    if not line then
        AVMRuntime.throw("RangeError", 2006, "The supplied index is out of bounds.")
    end
    return line
end

-- A field of the node, null when it has none.
function readField(this, field)
    local value = rawget(this, "__node")[field]
    if value == nil then
        return NULL
    end
    return value
end

-- A null `value` leaves the field of the node without one.
function writeField(this, field, value)
    if value == NULL then
        value = nil
    end
    rawget(this, "__node"):setField(field, value)
end

-- `part` is "border" or "background".
function setBoxColor(this, part, color)
    local node = rawget(this, "__node")
    if node[part] then
        node:setField(part, color)
    end
end

Bridge.TextField = {
    methods = methods,
    getters = getters,
    setters = setters,
    newNode = newNode,
}

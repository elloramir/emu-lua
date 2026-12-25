-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The triangles that draw a TextField: its background and border, the letters of the lines that
-- show, what is selected and the caret. In the form the Tessellator gives them, for
-- GeometryCache:make.
TextMesh = {}

local GUTTER = TextLayout.GUTTER
local RETURN = 13
local BULLET = 0x2022
local BULLET_LEFT = 18 -- pixels from the bullet to the text
local PAINT_SOLID = 0 -- the paint of a vertex that has its own color
local UNDERLINE_AT, UNDERLINE_SIZE = 0.12, 0.06 -- of the size of the letters
local SELECTION, SELECTED_TEXT = 0x000000, 0xFFFFFF
local QUAD = { 0, 1, 2, 0, 2, 3 }

local addBox, addLine, addCaret, addGlyph, addRect, addCorner

function TextMesh.build(field)
    local out = { vertices = {}, indices = {}, paints = {}, count = 0 }
    local layout = field:lines()
    addBox(out, field)

    -- the origin of the layout, moved so that the first line that shows is at the top
    local lines = layout.lines
    local first = math.max(1, math.min(field.scrollLine, #lines))
    local left = field.x0 + GUTTER - field.scrollX
    local top = field.y0 + GUTTER - lines[first].y

    -- a line that is cut by the bottom does not show, unless it is the only one
    for number = first, #lines do
        local line = lines[number]
        local bottom = top + line.y + line.ascent + line.descent
        if number > first and bottom > field.y1 + 1 then
            break
        end
        addLine(out, field, layout, line, left, top)
    end

    if field.isCaretShown and field.selectionFrom == field.selectionTo then
        addCaret(out, field, layout, left, top)
    end
    return out
end

function addBox(out, field)
    local x0, y0, x1, y1 = field.x0, field.y0, field.x1, field.y1
    if field.background then
        addRect(out, x0, y0, x1, y1, field.background)
    end
    if field.border then
        addRect(out, x0, y0, x1, y0 + 1, field.border)
        addRect(out, x0, y1 - 1, x1, y1, field.border)
        addRect(out, x0, y0, x0 + 1, y1, field.border)
        addRect(out, x1 - 1, y0, x1, y1, field.border)
    end
end

-- `left` and `top` are where the layout has its 0, 0.
function addLine(out, field, layout, line, left, top)
    local lineTop = top + line.y
    local baseline = lineTop + line.ascent
    if line.hasBullet then
        addGlyph(out, BULLET, line.format, left + line.x - BULLET_LEFT, baseline)
    end

    -- the characters of the line that are selected: none without the focus
    local selectedFrom, selectedTo = 0, 0
    if field.isFocused then
        selectedFrom = math.min(field.selectionFrom, field.selectionTo)
        selectedTo = math.max(field.selectionFrom, field.selectionTo)
    end

    for i = line.first, line.last do
        local place = layout.places[i]
        if place then
            local code, format = layout.codes[i], field.formats[i]
            local x = left + place + line.shift
            local color = format.color
            if i >= selectedFrom and i < selectedTo then
                local right = x + TextLayout.advanceOf(code, format)
                addRect(out, x, lineTop, right, baseline + line.descent, SELECTION)
                color = SELECTED_TEXT
            end
            -- what is out of the sides is not drawn
            if x > field.x0 - format.size and x < field.x1 then
                addGlyph(out, code, format, x, baseline, color)
            end
        end
    end
end

function addCaret(out, field, layout, left, top)
    local x, y, line = TextLayout.placeOf(layout, field.selectionTo)
    addRect(out, left + x, top + y, left + x + 1, top + y + line.ascent + line.descent,
        field.format.color)
end

-- `color` is the one of the format when nil.
function addGlyph(out, code, format, x, baseline, color)
    if code == RETURN then
        return
    end
    local glyph = TextLayout.faceOf(format):glyph(code)
    if not glyph then
        return
    end
    color = color or format.color

    -- its triangles, from ems to pixels
    local r, g, b = Color.fromHex(color)
    local size, base = format.size, out.count
    local points = glyph.vertices
    for i = 1, #points, 2 do
        addCorner(out, x + points[i] * size, baseline + points[i + 1] * size, r, g, b)
    end
    local indices = out.indices
    local count = #indices
    for i, index in ipairs(glyph.indices) do
        indices[count + i] = base + index
    end

    if format.underline then
        local y = baseline + size * UNDERLINE_AT
        addRect(out, x, y, x + TextLayout.advanceOf(code, format), y + size * UNDERLINE_SIZE, color)
    end
end

function addRect(out, x0, y0, x1, y1, color)
    local r, g, b = Color.fromHex(color)
    local base = out.count
    addCorner(out, x0, y0, r, g, b)
    addCorner(out, x1, y0, r, g, b)
    addCorner(out, x1, y1, r, g, b)
    addCorner(out, x0, y1, r, g, b)
    local indices = out.indices
    for _, index in ipairs(QUAD) do
        indices[#indices + 1] = base + index
    end
end

-- A vertex, with the numbers and the order of Tessellator.STRIDE.
function addCorner(out, x, y, r, g, b)
    local list = out.vertices
    local n = out.count * Tessellator.STRIDE
    list[n + 1], list[n + 2] = x, y
    list[n + 3], list[n + 4], list[n + 5] = 0, 0, PAINT_SOLID
    list[n + 6], list[n + 7], list[n + 8], list[n + 9] = r, g, b, 1
    out.count = out.count + 1
end

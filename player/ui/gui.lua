-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- An immediate mode interface: there are no objects to make and keep. Each frame, between
-- Gui.beginFrame and Gui.endFrame, who has something to show calls a function for each widget,
-- which draws it and answers whether it was used:
--   if Gui.button("Open") then ... end
--   isOn, hasChanged = Gui.checkbox("Cache", isOn)
-- Widgets go one under the other in a window, or one beside the other in the bar.
-- Reference: https://github.com/ocornut/imgui/wiki/About-the-IMGUI-paradigm
Gui = {}

Gui.BAR_HEIGHT = 22

local PADDING = 8 -- between the sides of a window and what is in it
local GAP     = 5 -- between two widgets
local ROW     = 21 -- height of a widget
local LINE    = 17 -- of a line of a list
local NOTCH   = 3 -- lines that a notch of the wheel is
local INDENT  = 6 -- from the side of a widget to its text
local BLINK   = 0.5 -- seconds the caret takes to go away, and to come back

local CUT = "..." -- in the place of what does not fit

-- the dark style of Dear ImGui
local TEXT        = { 1, 1, 1, 1 }
local FAINT       = { 0.5, 0.5, 0.5, 1 }
local WINDOW      = { 0.06, 0.06, 0.06, 0.96 }
local BORDER      = { 0.43, 0.43, 0.50, 0.5 }
local BAR         = { 0.14, 0.14, 0.14, 1 }
local TITLE       = { 0.16, 0.29, 0.48, 1 }
local FRAME       = { 0.16, 0.29, 0.48, 0.54 }
local FRAME_OVER  = { 0.26, 0.59, 0.98, 0.40 }
local BUTTON      = { 0.26, 0.59, 0.98, 0.40 }
local BUTTON_OVER = { 0.26, 0.59, 0.98, 1 }
local BUTTON_DOWN = { 0.06, 0.53, 0.98, 1 }
local MARK        = { 0.26, 0.59, 0.98, 1 }
local SELECTION   = { 0.26, 0.59, 0.98, 0.35 }

local mouse = { x = 0, y = 0, isDown = false, isPressed = false, isReleased = false }
local keys = {} -- pressed since the last frame
local typed = "" -- text since the last frame
local wheel = 0 -- notches since the last frame, up is more

local font
local areas = {} -- { id, x, y, width, height } of this frame, the ones in front last
local lastAreas = {} -- of the last frame: what is under the mouse is known before it is drawn
local hovered = nil -- id of the area the mouse is on
local active = nil -- the widget the button went down on
local focused = nil -- the text input that takes the keys
local isAllSelected = false -- the next key replaces the text of it
local openMenu = nil -- name of the one that is open
local windows = {} -- title -> { x, y, height }
local dragged = nil -- { window, dx, dy }
local scrolls = {} -- id of a list -> lines above the first that is seen, nil at the end

-- Where widgets go now: { id, x, y, width, isRow }
local place

local themed = nil -- the colors that were there before a window with its own

local areaAt, fill, frame, write, fit, isOver, takeRow, press, isShortcut, editText
local scrollList, listLine, menuSize, paint

function Gui.beginFrame()
    font = font or love.graphics.newFont(13)
    love.graphics.push("all")
    love.graphics.reset()
    love.graphics.setFont(font)
    lastAreas, areas = areas, {}
    hovered = areaAt(mouse.x, mouse.y)
    if mouse.isPressed then
        focused = nil
    end
end

function Gui.endFrame()
    -- a press on anything else closes the menu
    if mouse.isPressed and openMenu and not areaAt(mouse.x, mouse.y) then
        openMenu = nil
    end
    if not mouse.isDown then
        active, dragged = nil, nil
    end
    mouse.isPressed, mouse.isReleased = false, false
    keys, typed, wheel = {}, "", 0
    love.graphics.pop()
end

-- The events of the window. They answer whether the event was for the interface, and so is not for
-- what is behind it.

function Gui.mouseMoved(x, y)
    mouse.x, mouse.y = x, y
    return active ~= nil or areaAt(x, y) ~= nil
end

function Gui.mousePressed(x, y)
    mouse.x, mouse.y = x, y
    mouse.isDown, mouse.isPressed = true, true
    return openMenu ~= nil or areaAt(x, y) ~= nil
end

function Gui.mouseReleased(x, y)
    mouse.x, mouse.y = x, y
    mouse.isDown, mouse.isReleased = false, true
    return active ~= nil or areaAt(x, y) ~= nil
end

function Gui.wheelMoved(notches)
    local isMine = areaAt(mouse.x, mouse.y) ~= nil
    if isMine then
        wheel = wheel + notches
    end
    return isMine
end

function Gui.keyPressed(key)
    if focused then
        keys[#keys + 1] = key
    end
    return focused ~= nil
end

function Gui.textInput(text)
    if focused then
        typed = typed .. text
    end
    return focused ~= nil
end

-- The bar on top of the window. Ends with Gui.endBar.
function Gui.beginBar()
    local width = love.graphics.getWidth()
    areas[#areas + 1] = { id = "bar", x = 0, y = 0, width = width, height = Gui.BAR_HEIGHT }
    fill(BAR, 0, 0, width, Gui.BAR_HEIGHT)
    place = { id = "bar", x = PADDING, y = 0, width = width, isRow = true }
end

function Gui.endBar()
    place = nil
end

-- Text at the right end of the bar.
function Gui.barStatus(text)
    write(FAINT, text, place.width - font:getWidth(text) - PADDING, 0, Gui.BAR_HEIGHT)
end

-- A menu of the bar. When it answers true its items come next, and then Gui.endMenu. `items` are
-- the texts it will have: they say how wide it is before it is drawn.
function Gui.beginMenu(name, items)
    local width = font:getWidth(name) + 2 * PADDING
    local x = place.x
    place.x = x + width
    local isHere = isOver("bar", x, 0, width, Gui.BAR_HEIGHT)
    if isHere and mouse.isPressed then
        openMenu = openMenu ~= name and name or nil
    elseif isHere and openMenu then
        openMenu = name -- from one to the other with no click
    end
    if isHere or openMenu == name then
        fill(FRAME_OVER, x, 0, width, Gui.BAR_HEIGHT)
    end
    write(TEXT, name, x + PADDING, 0, Gui.BAR_HEIGHT)
    if openMenu ~= name then
        return false
    end

    local menuWidth, height = menuSize(items)
    areas[#areas + 1] =
        { id = "menu", x = x, y = Gui.BAR_HEIGHT, width = menuWidth, height = height }
    fill(WINDOW, x, Gui.BAR_HEIGHT, menuWidth, height)
    frame(x, Gui.BAR_HEIGHT, menuWidth, height)
    place = { id = "menu", x = x, y = Gui.BAR_HEIGHT + GAP, width = menuWidth, bar = place }
    return true
end

function Gui.endMenu()
    place = place.bar
end

-- `isMarked` is nil for one that is not turned on and off.
function Gui.menuItem(text, shortcut, isMarked)
    local x, y, width = place.x, place.y, place.width
    place.y = y + ROW
    local isHere = isOver("menu", x, y, width, ROW)
    if isHere then
        fill(FRAME_OVER, x + 1, y, width - 2, ROW)
    end
    if isMarked then
        fill(MARK, x + PADDING, y + 7, 7, 7)
    end
    write(TEXT, text, x + PADDING + 16, y, ROW)
    if shortcut then
        write(FAINT, shortcut, x + width - font:getWidth(shortcut) - PADDING, y, ROW)
    end
    if isHere and mouse.isReleased then
        openMenu = nil
        return true
    end
    return false
end

-- A window that can be dragged. Answers false when its cross was pressed. Ends with Gui.endWindow.
-- `left` is where it shows the first time, the middle when nil. `theme` gives colors of its own,
-- { window, title, frame, over, button, down, mark }, each { r, g, b, a }.
function Gui.beginWindow(title, width, left, theme)
    local screenWidth, screenHeight = love.graphics.getDimensions()
    local window = windows[title]
    if not window then
        local x = left or math.floor((screenWidth - width) / 2)
        window = { x = x, y = 60, height = 0 }
        windows[title] = window
    end
    if dragged and dragged.window == window then
        window.x, window.y = mouse.x - dragged.dx, mouse.y - dragged.dy
    end
    -- always with something to hold
    window.x = math.max(60 - width, math.min(window.x, screenWidth - 60))
    window.y = math.max(Gui.BAR_HEIGHT, math.min(window.y, screenHeight - ROW))

    if theme then
        themed = { window = WINDOW, title = TITLE, frame = FRAME, over = FRAME_OVER,
            button = BUTTON, down = BUTTON_DOWN, mark = MARK, buttonOver = BUTTON_OVER }
        paint(theme)
    end

    local x, y = window.x, window.y
    areas[#areas + 1] = { id = title, x = x, y = y, width = width, height = window.height }
    fill(WINDOW, x, y, width, window.height)
    fill(TITLE, x, y, width, ROW)
    frame(x, y, width, window.height)
    write(TEXT, title, x + PADDING, y, ROW)

    local isOnCross = isOver(title, x + width - ROW, y, ROW, ROW)
    write(isOnCross and TEXT or FAINT, "x", x + width - 15, y, ROW)
    if isOver(title, x, y, width - ROW, ROW) and mouse.isPressed then
        dragged = { window = window, dx = mouse.x - x, dy = mouse.y - y }
        active = title
    end
    place = { id = title, x = x + PADDING, y = y + ROW + PADDING, width = width - 2 * PADDING,
        window = window }
    return not (isOnCross and mouse.isPressed)
end

function Gui.endWindow()
    -- it is as tall in the next frame
    place.window.height = place.y - GAP + PADDING - place.window.y
    place = nil
    if themed then
        paint(themed)
        themed = nil
    end
end

-- The next widgets, one for each share of the width, go side by side in one row.
function Gui.columns(shares)
    place.columns = { shares = shares, index = 1, offset = 0 }
end

-- Leaves a column, or a row, empty.
function Gui.space()
    takeRow()
end

-- Squares of colors, numbers as 0xRRGGBB. Answers the one that is chosen, and whether that
-- changed just now.
function Gui.swatches(text, colors, value)
    local x, y, width = takeRow()
    local labelWidth = math.floor(width * 0.3)
    local cell = math.floor((width - labelWidth) / #colors)
    write(TEXT, fit(text, labelWidth), x, y, ROW)
    local hasChanged = false
    for i, color in ipairs(colors) do
        local cellX = x + labelWidth + (i - 1) * cell
        local _, _, isUsed = press(text .. i, cellX, y, cell - 2)
        if isUsed and value ~= color then
            value, hasChanged = color, true
        end
        local red, green = math.floor(color / 0x10000), math.floor(color / 0x100) % 0x100
        fill({ red / 255, green / 255, color % 0x100 / 255, 1 }, cellX, y, cell - 2, ROW)
        if value == color then
            love.graphics.setColor(TEXT)
            love.graphics.rectangle("line", cellX + 1.5, y + 1.5, cell - 5, ROW - 3)
        end
    end
    return value, hasChanged
end

function Gui.label(text, isFaint)
    local x, y, width = takeRow()
    write(isFaint and FAINT or TEXT, fit(text, width), x, y, ROW)
end

-- A line with the name of the group of widgets under it.
function Gui.separator(text)
    local x, y, width = takeRow()
    local textWidth = font:getWidth(text)
    write(MARK, text, x, y, ROW)
    fill(BORDER, x + textWidth + PADDING, y + ROW / 2, width - textWidth - PADDING, 1)
end

-- `width` is all there is when it is nil.
function Gui.button(text, width)
    local x, y, whole = takeRow()
    width = width or whole
    local isHere, isHeld, isUsed = press(text, x, y, width)
    local color = BUTTON
    if isHeld then
        color = BUTTON_DOWN
    elseif isHere then
        color = BUTTON_OVER
    end
    fill(color, x, y, width, ROW)
    local shown = fit(text, width - 2 * INDENT)
    write(TEXT, shown, x + math.floor((width - font:getWidth(shown)) / 2), y, ROW)
    return isUsed
end

-- Answers whether it is on, and whether that changed just now.
function Gui.checkbox(text, isOn)
    local x, y, width = takeRow()
    local isHere, _, isUsed = press(text, x, y, width)
    if isUsed then
        isOn = not isOn
    end
    fill(isHere and FRAME_OVER or FRAME, x, y + 2, ROW - 4, ROW - 4)
    if isOn then
        fill(MARK, x + 4, y + 6, ROW - 12, ROW - 12)
    end
    write(TEXT, fit(text, width - ROW - 3), x + ROW + 3, y, ROW)
    return isOn, isUsed
end

-- One of a few values, each { text, value }, side by side. Answers the one that is chosen, and
-- whether that changed just now.
function Gui.choice(text, options, value)
    local x, y, width = takeRow()
    local labelWidth = math.floor(width * 0.4)
    local cell = math.floor((width - labelWidth) / #options)
    write(TEXT, text, x, y, ROW)
    local hasChanged = false
    for i, option in ipairs(options) do
        local cellX = x + labelWidth + (i - 1) * cell
        local isHere, _, isUsed = press(text .. i, cellX, y, cell - 2)
        if isUsed and value ~= option[2] then
            value, hasChanged = option[2], true
        end
        local color = isHere and FRAME_OVER or FRAME
        if value == option[2] then
            color = BUTTON_DOWN
        end
        fill(color, cellX, y, cell - 2, ROW)
        local left = math.floor((cell - 2 - font:getWidth(option[1])) / 2)
        write(TEXT, option[1], cellX + left, y, ROW)
    end
    return value, hasChanged
end

-- A line of text. Answers it, and whether enter was pressed. `hint` shows while it is empty.
function Gui.textInputLine(id, text, hint)
    local x, y, width = takeRow()
    local isHere = isOver(place.id, x, y, width, ROW)
    if isHere and mouse.isPressed then
        Gui.focus(id)
    end
    local isEntered = false
    local isFocused = focused == id
    if isFocused then
        text, isEntered = editText(text)
    end

    fill(isFocused and FRAME_OVER or FRAME, x, y, width, ROW)
    local textWidth = font:getWidth(text)
    -- the end is what is seen of a long one
    local textX = x + INDENT - math.max(0, textWidth - width + 3 * INDENT)
    love.graphics.setScissor(x, y, width, ROW)
    if isFocused and isAllSelected then
        fill(SELECTION, textX, y + 2, textWidth, ROW - 4)
    end
    if text == "" then
        write(FAINT, hint or "", x + INDENT, y, ROW)
    else
        write(TEXT, text, textX, y, ROW)
    end
    if isFocused and love.timer.getTime() % (2 * BLINK) < BLINK then
        fill(TEXT, textX + textWidth + 1, y + 3, 1, ROW - 6)
    end
    love.graphics.setScissor()
    return text, isEntered
end

-- `rows` lines of a list of texts, that the wheel goes through. While the last one is seen, it goes
-- on being seen when others come. With `isFromTop` it starts on the first, and stays where it is.
-- Answers the number of the one that was pressed, nil for none.
function Gui.list(id, texts, rows, selected, isFromTop)
    local x, y, width = place.x, place.y, place.width
    local height = rows * LINE
    place.y = y + height + GAP
    local isHere = isOver(place.id, x, y, width, height)
    local top = scrollList(id, #texts - rows, isHere, isFromTop)

    local pressed = nil
    fill(FRAME, x, y, width, height)
    for i = top + 1, math.min(top + rows, #texts) do
        local lineY = y + (i - top - 1) * LINE
        if listLine(texts[i], x, lineY, width, i == selected) then
            pressed = i
        end
    end

    -- where it is in the whole
    if #texts > rows then
        local size = math.max(LINE, height * rows / #texts)
        fill(BORDER, x + width - 3, y + (height - size) * top / (#texts - rows), 3, size)
    end
    return pressed
end

-- Scrolls a list so that the line `index` is in the middle of its `rows`.
function Gui.reveal(id, index, rows)
    scrolls[id] = math.max(0, index - math.ceil(rows / 2))
end

-- Gives the keys to a text input, with all of it selected.
function Gui.focus(id)
    focused = id
    isAllSelected = true
end

-- Every widget and what is behind it get the keys and the mouse back.
function Gui.blur()
    focused, openMenu = nil, nil
end

-- Text in a box over a corner of the picture, at x, y.
function Gui.overlay(text, x, y)
    fill(WINDOW, x, y, font:getWidth(text) + 2 * INDENT, ROW)
    write(TEXT, text, x + INDENT, y, ROW)
end

-- The area in front at a point, nil for none.
function areaAt(x, y)
    local list = #areas > 0 and areas or lastAreas
    for i = #list, 1, -1 do
        local area = list[i]
        if x >= area.x and x < area.x + area.width
            and y >= area.y and y < area.y + area.height then
            return area.id
        end
    end
    return nil
end

function fill(color, x, y, width, height)
    love.graphics.setColor(color)
    love.graphics.rectangle("fill", x, y, width, height)
end

function frame(x, y, width, height)
    love.graphics.setColor(BORDER)
    love.graphics.rectangle("line", x + 0.5, y + 0.5, width - 1, height - 1)
end

-- In the middle of a row of that height.
function write(color, text, x, y, height)
    love.graphics.setColor(color)
    love.graphics.print(text, math.floor(x), y + math.floor((height - font:getHeight()) / 2))
end

-- The text with its middle cut out until it is at most `width` wide: of an address, the site and
-- the name of the file are what tells it from others.
function fit(text, width)
    if font:getWidth(text) <= width then
        return text
    end

    -- the most characters that fit, half of them at each end
    local low, high = 0, utf8.len(text) - 1
    local shown = CUT
    while low < high do
        local count = math.ceil((low + high) / 2)
        local tail = math.floor(count / 2)
        local head = text:sub(1, utf8.offset(text, count - tail + 1) - 1)
        local tried = head .. CUT .. text:sub(tail > 0 and utf8.offset(text, -tail) or #text + 1)
        if font:getWidth(tried) <= width then
            low, shown = count, tried
        else
            high = count - 1
        end
    end
    return shown
end

function isOver(id, x, y, width, height)
    return hovered == id and mouse.x >= x and mouse.x < x + width
        and mouse.y >= y and mouse.y < y + height
end

-- The room for the next widget: x, y and width.
function takeRow()
    local x, y = place.x, place.y
    local columns = place.columns
    if not columns then
        place.y = y + ROW + GAP
        return x, y, place.width
    end

    local free = place.width - GAP * (#columns.shares - 1)
    local width = math.floor(free * columns.shares[columns.index])
    x = x + columns.offset
    columns.index, columns.offset = columns.index + 1, columns.offset + width + GAP
    if columns.index > #columns.shares then
        place.columns = nil
        place.y = y + ROW + GAP
    end
    return x, y, width
end

function paint(theme)
    WINDOW, TITLE, FRAME = theme.window, theme.title, theme.frame
    FRAME_OVER, BUTTON, BUTTON_DOWN, MARK = theme.over, theme.button, theme.down, theme.mark
    BUTTON_OVER = theme.buttonOver or theme.down
end

-- Whether the mouse is on a widget, holds it, and was let go on it after it was pressed there.
function press(name, x, y, width)
    local id = place.id .. "/" .. name
    local isHere = isOver(place.id, x, y, width, ROW)
    if isHere and mouse.isPressed then
        active = id
    end
    local isMine = active == id
    return isHere, isMine and isHere, isMine and isHere and mouse.isReleased
end

function isShortcut()
    return love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui")
end

-- The text after what was typed, and whether enter was pressed. The caret is always at the end.
function editText(text)
    local isEntered = false
    for _, key in ipairs(keys) do
        if key == "return" or key == "kpenter" then
            isEntered = true
        elseif key == "escape" then
            focused = nil
        elseif key == "a" and isShortcut() then
            isAllSelected = true
        elseif key == "c" and isShortcut() then
            love.system.setClipboardText(text)
        elseif key == "v" and isShortcut() then
            local pasted = love.system.getClipboardText():gsub("%c", "")
            text = isAllSelected and pasted or text .. pasted
            isAllSelected = false
        elseif key == "backspace" then
            local last = utf8.offset(text, -1)
            text = (isAllSelected or not last) and "" or text:sub(1, last - 1)
            isAllSelected = false
        elseif key == "end" or key == "right" then
            isAllSelected = false
        end
    end
    if typed ~= "" then
        text = isAllSelected and typed or text .. typed
        isAllSelected = false
    end
    return text, isEntered
end

-- How many lines of a list are above the first that is seen, of the `last` there can be.
function scrollList(id, last, isHere, isFromTop)
    last = math.max(0, last)
    local top = math.min(scrolls[id] or (isFromTop and 0 or last), last)
    if isHere then
        top = math.max(0, math.min(top - wheel * NOTCH, last))
    end
    scrolls[id] = (isFromTop or top < last) and top or nil
    return top
end

-- Draws a line of a list. Answers whether it was pressed.
function listLine(text, x, y, width, isSelected)
    local isHere = isOver(place.id, x, y, width, LINE)
    if isSelected then
        fill(SELECTION, x, y, width, LINE)
    elseif isHere then
        fill(FRAME_OVER, x, y, width, LINE)
    end
    write(TEXT, fit(text, width - 2 * INDENT), x + INDENT, y, LINE)
    return isHere and mouse.isPressed
end

function menuSize(items)
    local width = 0
    for _, text in ipairs(items) do
        width = math.max(width, font:getWidth(text))
    end
    return width + 2 * PADDING + 90, #items * ROW + 2 * GAP
end

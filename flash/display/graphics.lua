-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.Graphics: what a script draws with, and GraphicsPathCommand, the numbers that its
-- drawPath takes.
--
-- First the Graphics of a node: fills and lines, kept as the shapes of a file are
-- (swf/shapebuilder.lua), so that everything on the stage is made of triangles by the same code.
-- They are made on the spot when it is first drawn: a script that draws wants to see it now. Then
-- the object of the scripts, which has it in `__drawing` and gives it the numbers of Flash.
-- References: https://github.com/ruffle-rs/ruffle/blob/master/core/src/drawing.rs and
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/Graphics.html
Graphics = Object:extend()

local rawget, rawset = rawget, rawset

local number = AVMValues.number

-- A circle is eight quadratic curves. The control point of each is where the tangents of its ends
-- meet: on the tangent of one, this far for a radius of 1 (the tangent of 22.5 degrees).
local CONTROL = 0.41421356
local DIAGONAL = 0.70710678 -- the sine and the cosine of 45 degrees, where two curves meet
local NO_RADIUS = 1e-9 -- a corner under it is a corner

local CUBIC_STEPS = 8 -- edges a cubic curve is made of

local MAX_RATIO = 255 -- of a color in a gradient: where its end is

-- What drawPath takes, and how many numbers each one reads.
local COMMANDS = {
    NO_OP = 0, -- none
    MOVE_TO = 1, -- 2
    LINE_TO = 2, -- 2
    CURVE_TO = 3, -- 4
    WIDE_MOVE_TO = 4, -- 4: two that mean nothing, and then those of MOVE_TO
    WIDE_LINE_TO = 5, -- 4: the same, with those of LINE_TO
    CUBIC_CURVE_TO = 6, -- 6
}

local display = AVMNatives.package("flash.display")

local closeFill, pushEdge, startPart, reach, arcCorner

-- `owner` is the node it is drawn in.
function Graphics:new(owner)
    self.owner = owner
    self.made = nil -- its triangles, false for none, nil to make them again
    self:clear()
end

function Graphics:clear()
    -- { builder, fills, lines }, from back to front: a fill and the lines over it, a ShapeBuilder
    -- and the styles its edges have
    self.parts = {}
    self.part = nil -- the one being drawn
    self.fill = nil -- style of the fill that is open
    self.line = nil -- style of the lines
    self.x, self.y = 0, 0 -- where the pen is
    self.startX, self.startY = 0, 0 -- where it was put down
    self.box = nil -- { x0, y0, x1, y1 }, nil when empty
    self:touch()
end

-- `style` as swf/shapestyles.lua gives one.
function Graphics:beginFill(style)
    closeFill(self)
    self.fill = style
    self.part = nil
    self.startX, self.startY = self.x, self.y
end

function Graphics:endFill()
    closeFill(self)
    self.fill = nil
    self.part = nil
    self:touch()
end

-- { width, color }, nil for no lines.
function Graphics:setLine(style)
    self.line = style
    local part = self.part
    if not part then
        return
    end
    local index = 0
    if style then
        index = #part.lines + 1
        part.lines[index] = style
    end
    part.builder:setStyles(nil, nil, index)
end

function Graphics:moveTo(x, y)
    closeFill(self)
    self.x, self.y = x, y
    self.startX, self.startY = x, y
    if self.part then
        self.part.builder.polyline = nil -- the next line does not go on from the last
    end
end

function Graphics:lineTo(x, y)
    pushEdge(self, x, y)
end

-- A quadratic curve: cx, cy is its control point.
function Graphics:curveTo(cx, cy, x, y)
    if not self.fill and not self.line then
        self.x, self.y = x, y
        return
    end
    startPart(self).builder:curve(self.x, self.y, cx, cy, x, y)
    reach(self, cx, cy)
    reach(self, x, y)
    self.x, self.y = x, y
end

function Graphics:cubicCurveTo(ax, ay, bx, by, x, y)
    local fromX, fromY = self.x, self.y
    for i = 1, CUBIC_STEPS do
        local t = i / CUBIC_STEPS
        local u = 1 - t
        local p, q, r, s = u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t
        self:lineTo(p * fromX + q * ax + r * bx + s * x, p * fromY + q * ay + r * by + s * y)
    end
end

function Graphics:drawRect(x, y, width, height)
    self:moveTo(x, y)
    self:lineTo(x + width, y)
    self:lineTo(x + width, y + height)
    self:lineTo(x, y + height)
    self:lineTo(x, y)
end

-- The corners are quarters of an ellipse of these two diameters.
function Graphics:drawRoundRect(x, y, width, height, ellipseWidth, ellipseHeight)
    local rx = math.min(math.abs(ellipseWidth), math.abs(width)) / 2
    local ry = math.min(math.abs(ellipseHeight), math.abs(height)) / 2
    self:drawCorners(x, y, width, height, { rx, ry, rx, ry, rx, ry, rx, ry })
end

-- `radii` are the two of each corner: top left, top right, bottom left, bottom right.
function Graphics:drawCorners(x, y, width, height, radii)
    if radii[1] < NO_RADIUS and radii[3] < NO_RADIUS
        and radii[5] < NO_RADIUS and radii[7] < NO_RADIUS then
        self:drawRect(x, y, width, height)
        return
    end

    -- from the right side, down and around
    local right, bottom = x + width, y + height
    self:moveTo(right, bottom - radii[8])
    arcCorner(self, right - radii[7], bottom - radii[8], radii[7], radii[8], 1, 0, 0, 1)
    self:lineTo(x + radii[5], bottom)
    arcCorner(self, x + radii[5], bottom - radii[6], radii[5], radii[6], 0, 1, -1, 0)
    self:lineTo(x, y + radii[2])
    arcCorner(self, x + radii[1], y + radii[2], radii[1], radii[2], -1, 0, 0, -1)
    self:lineTo(right - radii[3], y)
    arcCorner(self, right - radii[3], y + radii[4], radii[3], radii[4], 0, -1, 1, 0)
    self:lineTo(right, bottom - radii[8])
end

function Graphics:drawEllipse(x, y, width, height)
    local rx, ry = width / 2, height / 2
    self:drawCorners(x, y, width, height, { rx, ry, rx, ry, rx, ry, rx, ry })
end

-- What `other` has drawn so far. The parts are the same tables, not copies.
function Graphics:copyFrom(other)
    self.parts, self.part, self.fill, self.line = {}, nil, nil, nil
    for i, part in ipairs(other.parts) do
        self.parts[i] = part
    end
    self.box = other.box and { unpack(other.box) }
    self:touch()
end

-- What it draws is not the same.
function Graphics:touch()
    self.made = nil
    self.owner:changed()
end

function Graphics:isEmpty()
    return #self.parts == 0
end

function Graphics:bounds()
    local box = self.box
    if not box then
        return nil
    end
    return box[1], box[2], box[3], box[4]
end

-- The triangles, false for none.
function Graphics:geometry(cache)
    if self.made == nil then
        closeFill(self)
        local parts = {}
        for i, part in ipairs(self.parts) do
            parts[i] = part.builder:finish(part.fills, part.lines)
        end
        self.made = cache:make(Tessellator.shape({ parts = parts }))
    end
    return self.made
end

function Graphics:contains(x, y)
    local x0, y0, x1, y1 = self:bounds()
    if not x0 or x < x0 or x > x1 or y < y0 or y > y1 then
        return false
    end
    local geometry = self:geometry(Renderer.shared().geometry)
    return geometry and Triangles.contains(geometry, x, y) or false
end

-- A fill always ends where it started.
function closeFill(graphics)
    local isClosed = graphics.x == graphics.startX and graphics.y == graphics.startY
    if isClosed or not graphics.fill or not graphics.part then
        return
    end
    -- the edge that closes it has no line
    local builder = graphics.part.builder
    local line = builder.line
    builder.line = 0
    builder:edge(graphics.x, graphics.y, graphics.startX, graphics.startY)
    builder.line = line
    graphics.x, graphics.y = graphics.startX, graphics.startY
end

-- A straight edge from the pen to x, y, which leaves it there. With no style in use it only moves.
function pushEdge(graphics, x, y)
    if graphics.fill or graphics.line then
        reach(graphics, graphics.x, graphics.y)
        reach(graphics, x, y)
        startPart(graphics).builder:edge(graphics.x, graphics.y, x, y)
    end
    graphics.x, graphics.y = x, y
end

-- The part being drawn, or a new one with the styles in use.
function startPart(graphics)
    if graphics.made ~= nil or not graphics.part then
        graphics:touch()
    end
    if graphics.part then
        return graphics.part
    end

    -- with one style of each kind at the most: 0 is none
    local part = { builder = ShapeBuilder(), fills = {}, lines = {} }
    part.fills[1] = graphics.fill
    part.lines[1] = graphics.line
    part.builder:setStyles(0, #part.fills, #part.lines)
    graphics.part = part
    graphics.parts[#graphics.parts + 1] = part
    return part
end

-- Its box takes in x, y and the line around it.
function reach(graphics, x, y)
    local half = graphics.line and graphics.line.width / 2 or 0
    local box = graphics.box
    if not box then
        graphics.box = { x - half, y - half, x + half, y + half }
        graphics.owner:changed()
        return
    end
    if x - half < box[1] or y - half < box[2] or x + half > box[3] or y + half > box[4] then
        box[1], box[2] = math.min(box[1], x - half), math.min(box[2], y - half)
        box[3], box[4] = math.max(box[3], x + half), math.max(box[4], y + half)
        graphics.owner:changed()
    end
end

-- A quarter of an ellipse around cx, cy, from the direction ux, uy to vx, vy, in two curves.
function arcCorner(graphics, cx, cy, rx, ry, ux, uy, vx, vy)
    if rx < NO_RADIUS or ry < NO_RADIUS then
        graphics:lineTo(cx + (ux + vx) * rx, cy + (uy + vy) * ry)
        return
    end
    graphics:curveTo(
        cx + (ux + vx * CONTROL) * rx, cy + (uy + vy * CONTROL) * ry,
        cx + (ux + vx) * DIAGONAL * rx, cy + (uy + vy) * DIAGONAL * ry)
    graphics:curveTo(
        cx + (vx + ux * CONTROL) * rx, cy + (vy + uy * CONTROL) * ry,
        cx + vx * rx, cy + vy * ry)
end

-- What the scripts see.

local methods = {}

local drawingOf, colorOf, gradientOf

-- The `graphics` of a Sprite or a Shape, an object of the scripts, always the same one. The node
-- gets something to draw on when a script first asks for it.
function Graphics.of(object)
    local graphics = rawget(object, "__graphics")
    if graphics then
        return graphics
    end
    local node = rawget(object, "__node")
    node.graphics = node.graphics or Graphics(node)
    graphics = AVMClass.allocate(AVMClass.traitsOf(display.Graphics))
    rawset(graphics, "__drawing", node.graphics)
    rawset(object, "__graphics", graphics)
    return graphics
end

function methods.clear(this)
    drawingOf(this):clear()
end

-- Styles.

function methods.beginFill(this, color, alpha)
    drawingOf(this):beginFill({ kind = "solid", color = colorOf(color, alpha) })
end

-- The spread, the interpolation and the focal point that can come after `matrix` are ignored: past
-- its ends the gradient keeps the last color, it is mixed in RGB, and a radial one has its focus
-- in the center.
function methods.beginGradientFill(this, kind, colors, alphas, ratios, matrix)
    drawingOf(this):beginFill(gradientOf(kind, colors, alphas, ratios, matrix))
end

function methods.beginBitmapFill(this)
    Report.missing("flash.display.Graphics.beginBitmapFill")
    drawingOf(this):endFill()
end

function methods.endFill(this)
    drawingOf(this):endFill()
end

-- No thickness, or NaN, is no line.
function methods.lineStyle(this, thickness, color, alpha)
    thickness = number(thickness)
    if thickness ~= thickness then
        drawingOf(this):setLine(nil)
        return
    end
    drawingOf(this):setLine({ width = thickness, color = colorOf(color, alpha) })
end

-- A line has one color: the first one of the gradient.
function methods.lineGradientStyle(this, _, colors, alphas)
    local drawing = drawingOf(this)
    local line = drawing.line
    if line and colors.length > 0 then
        drawing:setLine({ width = line.width, color = colorOf(colors[0], alphas[0]) })
    end
end

-- Lines are not made of pictures: the style they had goes on.
function methods.lineBitmapStyle()
end

-- Lines.

function methods.moveTo(this, x, y)
    drawingOf(this):moveTo(number(x), number(y))
end

function methods.lineTo(this, x, y)
    drawingOf(this):lineTo(number(x), number(y))
end

function methods.curveTo(this, cx, cy, x, y)
    drawingOf(this):curveTo(number(cx), number(cy), number(x), number(y))
end

function methods.cubicCurveTo(this, ...)
    drawingOf(this):cubicCurveTo(...)
end

-- `commands` is a list of COMMANDS, and `data` the numbers of all of them in a row. The winding
-- that can come after them is ignored: it is always "evenOdd", what Flash does without it.
function methods.drawPath(this, commands, data)
    local drawing, at = drawingOf(this), 0
    for i = 0, commands.length - 1 do
        local command = commands[i]
        if command == COMMANDS.WIDE_MOVE_TO then
            command, at = COMMANDS.MOVE_TO, at + 2
        elseif command == COMMANDS.WIDE_LINE_TO then
            command, at = COMMANDS.LINE_TO, at + 2
        end

        if command == COMMANDS.MOVE_TO then
            drawing:moveTo(number(data[at]), number(data[at + 1]))
            at = at + 2
        elseif command == COMMANDS.LINE_TO then
            drawing:lineTo(number(data[at]), number(data[at + 1]))
            at = at + 2
        elseif command == COMMANDS.CURVE_TO then
            drawing:curveTo(number(data[at]), number(data[at + 1]), number(data[at + 2]),
                number(data[at + 3]))
            at = at + 4
        elseif command == COMMANDS.CUBIC_CURVE_TO then
            drawing:cubicCurveTo(number(data[at]), number(data[at + 1]), number(data[at + 2]),
                number(data[at + 3]), number(data[at + 4]), number(data[at + 5]))
            at = at + 6
        end
    end
end

-- Whole shapes.

function methods.drawRect(this, x, y, width, height)
    drawingOf(this):drawRect(number(x), number(y), number(width), number(height))
end

-- The ellipses are the size of the corners, twice their radius. Without its height they are round.
function methods.drawRoundRect(this, x, y, width, height, ellipseWidth, ellipseHeight)
    ellipseWidth = number(ellipseWidth)
    if ellipseHeight == nil or ellipseHeight ~= ellipseHeight then
        ellipseHeight = ellipseWidth
    end
    drawingOf(this):drawRoundRect(number(x), number(y), number(width), number(height),
        ellipseWidth, ellipseHeight)
end

-- A radius for each corner.
function methods.drawRoundRectComplex(this, x, y, width, height, topLeft, topRight, bottomLeft,
        bottomRight)
    drawingOf(this):drawCorners(x, y, width, height, {
        topLeft, topLeft, topRight, topRight,
        bottomLeft, bottomLeft, bottomRight, bottomRight,
    })
end

function methods.drawCircle(this, x, y, radius)
    x, y, radius = number(x), number(y), number(radius)
    drawingOf(this):drawEllipse(x - radius, y - radius, radius * 2, radius * 2)
end

function methods.drawEllipse(this, x, y, width, height)
    drawingOf(this):drawEllipse(number(x), number(y), number(width), number(height))
end

function methods.drawTriangles()
    Report.missing("flash.display.Graphics.drawTriangles")
end

function methods.copyFrom(this, other)
    drawingOf(this):copyFrom(drawingOf(other))
end

function drawingOf(graphics)
    return rawget(graphics, "__drawing")
end

-- 0xRRGGBB and an alpha, black and opaque by default -> { r, g, b, a } from 0 to 1.
function colorOf(color, alpha)
    local r, g, b = Color.fromHex(color == nil and 0 or AVMValues.uint(color))
    alpha = alpha == nil and 1 or number(alpha)
    return { r, g, b, math.max(0, math.min(1, alpha)) }
end

-- A style of swf/shapestyles.lua, from arrays with one item for each color.
function gradientOf(kind, colors, alphas, ratios, matrix)
    local stops = {}
    for i = 0, colors.length - 1 do
        stops[i + 1] = {
            ratio = number(ratios[i]) / MAX_RATIO,
            color = colorOf(colors[i], alphas[i]),
        }
    end
    if #stops == 0 then
        return { kind = "solid", color = { 0, 0, 0, 0 } }
    end

    matrix = Matrix.plain(matrix)
    if not matrix then
        -- the square of the gradient goes from 0, 0 to 200, 200
        local scale = 200 / Matrix.GRADIENT_SIZE
        matrix = { a = scale, b = 0, c = 0, d = scale, tx = 100, ty = 100 }
    end
    return { kind = kind == "radial" and "radial" or "linear", stops = stops, matrix = matrix }
end

Bridge.GraphicsPathCommand = { statics = COMMANDS }

Bridge.Graphics = { methods = methods }

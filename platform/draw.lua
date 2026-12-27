-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What draws on the window or on a canvas, with a state that stays until it is changed: where to,
-- the coordinates, the color, the blend, the stencil, the scissor and the shader.
--
-- The state is a struct of C that each draw is given (emu_state, in native/emu_core.h). To change
-- it is to write in it; the C side finds out what the card has to be told.
--
-- Colors go from 0 to 1. The ones that are drawn are multiplied by their alpha on the way, unless
-- Draw.setBlend says that they already are.
Draw = {}

local MAX_DEPTH = 256 -- of the two stacks

local BLENDS = {
    alpha = Native.EMU_BLEND_ALPHA,
    add = Native.EMU_BLEND_ADD,
    subtract = Native.EMU_BLEND_SUBTRACT,
    multiply = Native.EMU_BLEND_MULTIPLY,
    screen = Native.EMU_BLEND_SCREEN,
    lighten = Native.EMU_BLEND_LIGHTEN,
    darken = Native.EMU_BLEND_DARKEN,
    replace = Native.EMU_BLEND_REPLACE,
}
local OFF, EQUAL = Native.EMU_STENCIL_OFF, Native.EMU_STENCIL_EQUAL
local MASKS = {
    replace = Native.EMU_STENCIL_REPLACE,
    increment = Native.EMU_STENCIL_INCREMENT,
    decrement = Native.EMU_STENCIL_DECREMENT,
}

local states = ffi.new("emu_state[?]", MAX_DEPTH)
local state = states + 0 -- the one in use
local depth = 0
-- the Lua objects of each state, by depth: the struct has only pointers, which do not stop the
-- collector from freeing them
local canvases, programs, fonts = {}, {}, {}

local places = ffi.new("double[?]", MAX_DEPTH * 6) -- a, b, c, d, tx, ty of each
local placeDepth = 0

local size = ffi.new("int[2]")

-- Keeps the state for Draw.pop to bring back.
function Draw.push()
    assert(depth < MAX_DEPTH - 1, "Draw.push without Draw.pop")
    ffi.copy(states + depth + 1, state, ffi.sizeof("emu_state"))
    canvases[depth + 1], programs[depth + 1] = canvases[depth], programs[depth]
    fonts[depth + 1] = fonts[depth]
    depth = depth + 1
    state = states + depth
end

function Draw.pop()
    assert(depth > 0, "Draw.pop without Draw.push")
    canvases[depth], programs[depth], fonts[depth] = nil, nil, nil
    depth = depth - 1
    state = states + depth
end

-- How many times it was pushed: for who has to pop what others left.
function Draw.depth()
    return depth
end

-- As it is when the program starts: the window, in its pixels.
function Draw.reset()
    ffi.fill(state, ffi.sizeof("emu_state"))
    canvases[depth], programs[depth], fonts[depth] = nil, nil, nil
    Draw.origin()
    Draw.setColor(1, 1, 1, 1)
    state.is_straight = 1
end

-- The coordinates.

-- As push and pop, for the coordinates alone, and with a stack of their own.
function Draw.pushPlace()
    assert(placeDepth < MAX_DEPTH, "Draw.pushPlace without Draw.popPlace")
    local place = places + placeDepth * 6
    place[0], place[1], place[2] = state.a, state.b, state.c
    place[3], place[4], place[5] = state.d, state.tx, state.ty
    placeDepth = placeDepth + 1
end

function Draw.popPlace()
    placeDepth = placeDepth - 1
    local place = places + placeDepth * 6
    state.a, state.b, state.c = place[0], place[1], place[2]
    state.d, state.tx, state.ty = place[3], place[4], place[5]
end

-- The pixels of what is drawn to.
function Draw.origin()
    state.a, state.b, state.c, state.d = 1, 0, 0, 1
    state.tx, state.ty = 0, 0
end

function Draw.translate(x, y)
    state.tx = state.a * x + state.c * y + state.tx
    state.ty = state.b * x + state.d * y + state.ty
end

function Draw.scale(scale)
    state.a, state.b = state.a * scale, state.b * scale
    state.c, state.d = state.c * scale, state.d * scale
end

-- Goes into the coordinates of a matrix, x' = a x + c y + tx and y' = b x + d y + ty.
function Draw.apply(a, b, c, d, tx, ty)
    local oa, ob, oc, od = state.a, state.b, state.c, state.d
    state.tx = oa * tx + oc * ty + state.tx
    state.ty = ob * tx + od * ty + state.ty
    state.a, state.b = oa * a + oc * b, ob * a + od * b
    state.c, state.d = oa * c + oc * d, ob * c + od * d
end

-- A point of the coordinates -> pixels of what is drawn to.
function Draw.toPixels(x, y)
    return state.a * x + state.c * y + state.tx, state.b * x + state.d * y + state.ty
end

-- The matrix from the coordinates to the pixels: a, b, c, d, tx, ty.
function Draw.place()
    return state.a, state.b, state.c, state.d, state.tx, state.ty
end

-- Where it is drawn to.

-- The window when `canvas` is nil. `stencil` is a canvas with one, or true to be lent one, that is
-- empty and is lost when the canvas changes.
function Draw.setCanvas(canvas, stencil)
    canvases[depth] = canvas
    state.canvas = canvas and canvas.handle
    state.layer = 0
    state.has_stencil = stencil == true and 1 or 0
    state.stencil_canvas = type(stencil) == "table" and stencil.handle or nil
end

-- The layer (from 1) of a canvas that is an array.
function Draw.setLayer(canvas, layer)
    Draw.setCanvas(canvas)
    state.layer = layer - 1
end

-- Nil for the window.
function Draw.canvas()
    return canvases[depth]
end

-- Width and height of what is drawn to.
function Draw.size()
    Native.emu_target_size(state, size, size + 1)
    return size[0], size[1]
end

-- How it is drawn.

-- One of BLENDS. `isStraight` says that the colors are not multiplied by their alpha yet.
function Draw.setBlend(blend, isStraight)
    state.blend = BLENDS[blend]
    state.is_straight = isStraight and 1 or 0
end

function Draw.setColor(r, g, b, a)
    local color = state.color
    color[0], color[1], color[2], color[3] = r, g, b, a or 1
end

-- Nil for the plain one.
function Draw.setProgram(program)
    programs[depth] = program
    state.shader = program and program.handle
end

function Draw.setFont(font)
    fonts[depth] = font
end

-- Only inside a rectangle of pixels of what is drawn to, whatever the coordinates are. Everywhere
-- without one.
function Draw.setScissor(x, y, width, height)
    state.has_scissor = x and 1 or 0
    if x then
        state.left, state.top = x, y
        state.width, state.height = math.max(0, width), math.max(0, height)
    end
end

-- Only where the stencil is `level`. Everywhere without it.
function Draw.setLevel(level)
    state.stencil = level and EQUAL or OFF
    state.level = level or 0
end

-- What is drawn from here on changes the stencil and is not seen, until Draw.setLevel. `how` is one
-- of MASKS, and `level` what "replace" writes.
function Draw.setMask(how, level)
    state.stencil = MASKS[how]
    state.level = level or 0
end

-- What draws.

-- Fills what is drawn to, inside the scissor, with a premultiplied color, and empties the stencil.
function Draw.clear(r, g, b, a)
    Native.emu_clear(state, r, g, b, a)
end

function Draw.clearStencil()
    Native.emu_clear_stencil(state)
end

function Draw.texture(texture, x, y, scaleX, scaleY)
    Native.emu_draw_texture(state, texture.handle, x or 0, y or 0,
        texture.width * (scaleX or 1), texture.height * (scaleY or scaleX or 1), 0, 0, 1, 1)
end

-- The part of a texture at left, top, of width by height, with its corner at x, y.
function Draw.piece(texture, left, top, width, height, x, y)
    local w, h = texture.width, texture.height
    Native.emu_draw_texture(state, texture.handle, x, y, width, height,
        left / w, top / h, (left + width) / w, (top + height) / h)
end

function Draw.rectangle(x, y, width, height)
    Native.emu_draw_rectangle(state, x, y, width, height)
end

-- The outline of a rectangle, one wide and with its middle on the sides.
function Draw.frame(x, y, width, height)
    Draw.rectangle(x - 0.5, y - 0.5, width + 1, 1)
    Draw.rectangle(x - 0.5, y + height - 0.5, width + 1, 1)
    Draw.rectangle(x - 0.5, y + 0.5, 1, height - 1)
    Draw.rectangle(x + width - 0.5, y + 0.5, 1, height - 1)
end

function Draw.text(text, x, y)
    local font = fonts[depth] or Typeface.default()
    text = tostring(text)
    Native.emu_draw_text(state, font.handle, text, #text, x, y)
end

-- `count` indices of a MeshBuffer, from the one number `first` (from 0) on. It needs a program: the
-- plain one only draws textures.
function Draw.mesh(buffer, first, count)
    Native.emu_draw_mesh(state, buffer.handle, first, count)
end

-- Copies to `canvas`, that is as big, a rectangle of what was drawn so far on the one that is set.
-- It has no antialiasing of its own.
function Draw.copyTo(canvas, x0, y0, x1, y1)
    Native.emu_canvas_grab(state, canvas.handle, x0, y0, x1, y1)
end

Draw.reset()

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- How each blend mode of Flash is drawn: a list of passes, each one draw with a blend state of
-- love.graphics and a `mode` of the shaders, which says what color they give to that state.
--
-- Most need one pass. Hard light needs two, and the blends that no state can do read what is under
-- the shape from a copy of it (render/backdrop.lua).
-- References: chapter 3, PlaceObject3, "BlendMode", of
-- https://open-flash.github.io/mirrors/swf-spec-19.pdf and
-- https://github.com/ruffle-rs/ruffle/blob/master/render/wgpu/src/blend.rs
Blend = {}

-- The modes. For a straight alpha color, the shaders give:
Blend.OVER       = 0 -- the color, premultiplied
local MULTIPLY   = 1 -- the color where the shape is, white (no change) where it is not
local DARK       = 2 -- half of hard light: twice the channels under one half, white over it
local LIGHT      = 3 -- the other half: twice the channels over one half less one, black under it
local OVERLAY    = 4 -- these three mix the color with what is under it, and give the result
local DIFFERENCE = 5
local INVERT     = 6

-- The modes in the shaders, for them to include. `mode` is sent for each pass, and `backdrop` for
-- the passes with `needsBackdrop`.
Blend.CODE = [[
const float OVER = 0.0;
const float MULTIPLY = 1.0;
const float DARK = 2.0;
const float LIGHT = 3.0;
const float OVERLAY = 4.0;
const float DIFFERENCE = 5.0;
const float INVERT = 6.0;

uniform float mode;
uniform Image backdrop; // as big as the canvas that is drawn to

// Premultiplied to straight alpha.
vec4 straight(vec4 c) {
    return c.a > 0.0 ? vec4(c.rgb / c.a, c.a) : vec4(0.0);
}

// The straight color `over`, on the opaque color `under`.
vec3 mixed(vec3 over, vec3 under) {
    if (mode == INVERT) {
        return 1.0 - under;
    }
    if (mode == DIFFERENCE) {
        return abs(under - over);
    }
    // overlay: it multiplies what is dark under it, and screens what is light
    vec3 dark = 2.0 * under * over;
    vec3 light = 1.0 - 2.0 * (1.0 - under) * (1.0 - over);
    return mix(dark, light, step(0.5, under));
}

// What a straight alpha color gives to the blend state of the pass.
vec4 blended(vec4 c) {
    if (mode >= OVERLAY) {
        vec4 under = straight(Texel(backdrop, love_PixelCoord.xy / love_ScreenSize.xy));
        // where nothing is under, the shape keeps its own color
        return vec4(mix(c.rgb, mixed(c.rgb, under.rgb), under.a) * c.a, c.a);
    }
    if (mode == LIGHT) {
        return vec4(max(c.rgb * 2.0 - 1.0, 0.0) * c.a, 0.0);
    }
    if (mode == DARK) {
        return vec4(vec3(1.0 - c.a) + min(c.rgb * 2.0, 1.0) * c.a, 1.0);
    }
    if (mode == MULTIPLY) {
        return vec4(vec3(1.0 - c.a) + c.rgb * c.a, 1.0);
    }
    return vec4(c.rgb * c.a, c.a);
}
]]

local NORMAL = { { state = "alpha", mode = Blend.OVER } }
local ADD    = { { state = "add",   mode = Blend.OVER } }

-- Exact in two draws: a channel under one half multiplies by twice itself, and one over it screens
-- with twice itself less one.
local HARD_LIGHT = {
    { state = "multiply", mode = DARK },
    { state = "screen",   mode = LIGHT },
}

local PASSES = {
    screen     = { { state = "screen",   mode = Blend.OVER } },
    multiply   = { { state = "multiply", mode = MULTIPLY } },
    lighten    = { { state = "lighten",  mode = Blend.OVER } },
    darken     = { { state = "darken",   mode = MULTIPLY } }, -- white never is the darkest
    subtract   = { { state = "subtract", mode = Blend.OVER } },
    hardlight  = HARD_LIGHT,
    overlay    = { { state = "alpha", mode = OVERLAY,    needsBackdrop = true } },
    difference = { { state = "alpha", mode = DIFFERENCE, needsBackdrop = true } },
    invert     = { { state = "alpha", mode = INVERT,     needsBackdrop = true } },
}

-- The passes that draw shapes with a blend of Flash (nil is normal). Blends drawn the same way give
-- the same table. "add" is drawn as normal: the instances of its shapes are flagged as added
-- (render/instancebuffer.lua), so it does not need a draw of its own.
function Blend.passesOf(blend)
    return PASSES[blend] or NORMAL
end

-- The same for a picture, which has no instance to be flagged.
function Blend.passesOfPicture(blend)
    if blend == "add" then
        return ADD
    end
    return PASSES[blend] or NORMAL
end

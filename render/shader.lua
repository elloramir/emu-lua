-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The shaders that draw to the screen: the one of the scene, for all that is made of triangles, and
-- two small ones for what has a texture of its own.
--
-- In the one of the scene:
--   vertex  moves the vertex by the matrix of its instance (on its way from the matrix of the tick
--           before), opens the strokes to their width and reads the paint
--   pixel   takes the color of the paint, applies the color matrices, softens the edge of the
--           strokes and gives what the blend state of the draw needs (render/blend.lua)
--
-- A stroke is half a pixel wider on each side than its width, and fades there: the multisampling
-- alone has too few steps for a line of one pixel.
-- What they find already declared, and how they are given their values, is in platform/program.lua.
-- Reference: https://registry.khronos.org/OpenGL/specs/gl/GLSLangSpec.3.30.pdf
Shader = {}

local INSTANCE_TEXELS = 9 -- of render/instancebuffer.lua

-- The color matrix of all that is above a batch, or above a picture. Its columns are red, green...
local OUTER_CODE = [[
uniform mat4 outerColor;
uniform vec4 outerOffset;

vec4 outerColored(vec4 c) {
    return clamp(outerColor * c + outerOffset, 0.0, 1.0);
}
]]

-- What the vertex shader of the scene gives to the pixel shader: WAY is "out" in the first one and
-- "in" in the other.
local SHARED_CODE = [[
WAY vec2 vPaintCoord;
WAY vec4 vColor;

// the same in the three vertices of a triangle: its paint and its instance
flat WAY vec4 vPaint;  // kind, layer, width, height
flat WAY vec4 vRect;   // u0, v0, du, dv on the layer
flat WAY vec4 vRed;    // rows of the color matrix
flat WAY vec4 vGreen;
flat WAY vec4 vBlue;
flat WAY vec4 vAlpha;
flat WAY vec4 vOffset;
flat WAY float vAdded;
WAY float vSide; // 0 on the line of a stroke and in the fills, 1 on the edge of a stroke
]]

-- The layouts it reads are those of render/instancebuffer.lua and painttable.lua.
local VERTEX_CODE = [[
// aRef has the instance and the paint, from 0 to 1 for 0 to 65535
uniform sampler2D instances;
uniform vec4 fewInstances[FEW * 9]; // the same, for a batch that has only a few
uniform float isFew;
uniform sampler2D paints;
uniform float firstInstance; // instance of the batch that the block counts as 0
uniform float minHalfStroke; // pixels: no stroke is thinner than twice this
uniform float mixT; // 0: where it was in the tick before, 1: where it is

const float PI = 3.14159265;
const int INSTANCE_TEXELS = 9;
const int PAINT_TEXELS = 2;

// The width of the textures is 1024 (FloatImage.WIDTH).
vec4 fetchtexture(sampler2D source, int index) {
    return texelFetch(source, ivec2(index & 1023, index >> 10), 0);
}

vec4 fetchInstance(int index) {
    return isFew > 0.5 ? fewInstances[index] : fetchtexture(instances, index);
}

// The short way around from an angle to another.
float turn(float from, float to) {
    float delta = to - from;
    return delta - 2.0 * PI * floor((delta + PI) / (2.0 * PI));
}

// Turns and sizes each axis: mixing the numbers of the matrices would shrink what rotates.
vec4 mixMatrix(vec4 before, vec4 now) {
    if (mixT >= 1.0 || before == now) {
        return now;
    }
    float angleX = atan(before.y, before.x);
    float angleY = atan(before.z, before.w);
    angleX += turn(angleX, atan(now.y, now.x)) * mixT;
    angleY += turn(angleY, atan(now.z, now.w)) * mixT;
    float sizeX = mix(length(before.xy), length(now.xy), mixT);
    float sizeY = mix(length(before.zw), length(now.zw), mixT);
    return vec4(cos(angleX) * sizeX, sin(angleX) * sizeX, sin(angleY) * sizeY, cos(angleY) * sizeY);
}

void readColorMatrix(int base, bool hasMatrix) {
    if (hasMatrix) {
        vRed = fetchInstance(base + 3);
        vGreen = fetchInstance(base + 4);
        vBlue = fetchInstance(base + 5);
        vAlpha = fetchInstance(base + 6);
        vOffset = fetchInstance(base + 7);
    } else {
        vRed = vec4(1.0, 0.0, 0.0, 0.0);
        vGreen = vec4(0.0, 1.0, 0.0, 0.0);
        vBlue = vec4(0.0, 0.0, 1.0, 0.0);
        vAlpha = vec4(0.0, 0.0, 0.0, 1.0);
        vOffset = vec4(0.0);
    }
}

void main() {
    int instance = int(aRef.x * 65535.0 + firstInstance + 0.5) * INSTANCE_TEXELS;
    vec4 moves = fetchInstance(instance + 1);
    vec4 flags = fetchInstance(instance + 8);
    vAdded = flags.x;
    readColorMatrix(instance, flags.y > 0.5);

    int paint = int(aRef.y * 65535.0 + 0.5) * PAINT_TEXELS;
    vPaint = fetchtexture(paints, paint);
    vRect = fetchtexture(paints, paint + 1);
    vPaintCoord = aPaintCoord;
    vColor = aColor;

    vec4 m = mixMatrix(fetchInstance(instance), fetchInstance(instance + 2));
    vec2 move = mix(moves.xy, moves.zw, mixT);
    vec2 place = vec2(m.x * aPlace.x + m.z * aPlace.y + move.x,
                      m.y * aPlace.x + m.w * aPlace.y + move.y);

    // a stroke goes to its side: half its width, at least the minimum, and half a pixel to fade in
    // (paint 0 is a color, and only the strokes of a color have a place in the paint)
    vSide = 0.0;
    if (paint == 0 && aPaintCoord != vec2(0.0)) {
        vec2 side = vec2(m.x * aPaintCoord.x + m.z * aPaintCoord.y,
                         m.y * aPaintCoord.x + m.w * aPaintCoord.y);
        float pixels = length(view[0].xy * side.x + view[0].zw * side.y);
        if (pixels > 0.0) {
            place += side * ((max(pixels, minHalfStroke) + 0.5) / pixels);
            vSide = 1.0;
        }
    }
    gl_Position = project(place);
}
]]

local PIXEL_CODE = [[
uniform sampler2DArray atlas;

// The kinds of paint, the numbers of render/painttable.lua.
const float SOLID = 0.0;
const float LINEAR = 1.0;
const float RADIAL = 2.0;
const float BITMAP = 3.0;
const float REPEATING = 4.0;

// How much of the pixel is inside a stroke: all of it away from the edge.
float strokeCoverage() {
    return clamp((1.0 - vSide) / max(fwidth(vSide), 0.000001), 0.0, 1.0);
}

// The premultiplied color of the picture of a paint, on the atlas.
vec4 pictureColor(float kind) {
    if (kind == LINEAR || kind == RADIAL) {
        // linear goes from -1 to 1, radial is the distance to the center
        float t = kind == LINEAR ? vPaintCoord.x * 0.5 + 0.5 : length(vPaintCoord);
        return texture(atlas, vec3(vRect.x + clamp(t, 0.0, 1.0) * vRect.z, vRect.y, vPaint.y));
    }
    if (kind == BITMAP || kind == REPEATING) {
        vec2 place = vPaintCoord / vPaint.zw;
        place = kind == BITMAP ? clamp(place, 0.0, 1.0) : fract(place);
        return texture(atlas, vec3(vRect.xy + place * vRect.zw, vPaint.y));
    }
    return vec4(0.0);
}

// The straight alpha color of the paint: the color matrices work on those.
vec4 paintColor() {
    if (vPaint.x == SOLID) {
        return vColor;
    }
    return straight(pictureColor(vPaint.x));
}

void main() {
    // the color of the paint, changed by the matrix of the instance and then by the one of what is
    // above the batch
    vec4 c = paintColor();
    c = vec4(dot(vRed, c), dot(vGreen, c), dot(vBlue, c), dot(vAlpha, c)) + vOffset;
    c = outerColored(clamp(c, 0.0, 1.0));
    c.a *= strokeCoverage();

    // an added one says its alpha is 0, so that "over" keeps all that is under it
    if (mode == OVER && vAdded > 0.5) {
        outColor = vec4(c.rgb * c.a, 0.0);
        return;
    }
    outColor = blended(c);
}
]]

-- A bitmap, that has its own texture, in the current coordinates. It has no blend.
local PICTURE_CODE = [[
void main() {
    vec4 c = outerColored(straight(texture(picture, vPlace)));
    outColor = vec4(c.rgb * c.a, c.a);
}
]]

-- The picture of an object with its filters, over what is there with its blend.
local COMPOSITE_CODE = [[
void main() {
    outColor = blended(straight(texture(picture, vPlace)));
}
]]

local OUTER_UNIFORMS = { { "outerColor", 16 }, { "outerOffset", 4 } }

function Shader.new()
    local few = InstanceBuffer.FEW * INSTANCE_TEXELS
    return Program({
        vertex = "#define FEW " .. InstanceBuffer.FEW .. "\n#define WAY out\n"
            .. SHARED_CODE .. VERTEX_CODE,
        pixel = "#define WAY in\n" .. SHARED_CODE .. Blend.CODE .. OUTER_CODE .. PIXEL_CODE,
        uniforms = {
            { "outerColor", 16, 1, 1 }, { "outerOffset", 4, 1, 1 },
            { "mode", 1, 1, 2 },
            { "firstInstance", 1, 1, 3, true }, { "minHalfStroke", 1, 1, 3, true },
            { "mixT", 1, 1, 3, true }, { "isFew", 1, 1, 3, true },
            { "fewInstances", 4, few, 4, true },
        },
        textures = {
            { "atlas", true }, { "backdrop" },
            { "instances", false, true }, { "paints", false, true },
        },
    })
end

function Shader.newPicture()
    return Program({ pixel = Blend.CODE .. OUTER_CODE .. PICTURE_CODE, uniforms = OUTER_UNIFORMS })
end

function Shader.newComposite()
    return Program({
        pixel = Blend.CODE .. COMPOSITE_CODE,
        uniforms = { { "mode", 1 } },
        textures = { { "backdrop" } },
    })
end

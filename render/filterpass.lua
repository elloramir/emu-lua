-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- How each filter of Flash is drawn, and the pixel work of the soft ones, on canvases with
-- premultiplied colors: a blur is a box blur done `quality` times, a glow is the blur of the alpha
-- painted in one color, and a drop shadow is a glow that is moved. The sizes of a filter are pixels
-- of the stage.
--
-- The `filters` of a node is a list of
--   { matrix }                   a color matrix, which goes with the colors of the object (see
--                                Color.ofFilter)
--   { rim = { radius, color } }  a hard glow, so strong that it is an outline: how far it reaches,
--                                and the color matrix that paints what it is around. It is drawn
--                                without a picture of the object (render/batchcompiler.lua)
--   { soft = values }            a blur (`isBlur`), or any other glow or shadow, drawn on a picture
--                                of the object (render/filtercache.lua). The values are those of
--                                SwfFilters.read
-- References: chapter 3, "Blur filter", "Drop Shadow filter" and "Glow filter", of
-- https://open-flash.github.io/mirrors/swf-spec-19.pdf and
-- https://github.com/ruffle-rs/ruffle/blob/master/render/wgpu/src/filters/glow.rs
FilterPass = {}

local MAX_TAPS = 32 -- on each side: a wider blur samples farther apart
local MAX_SIDE = 65536 -- more than the side of any canvas
local GRAIN = 32    -- sizes are rounded up to it, so a canvas serves more than one object

local MAX_QUALITY  = 3 -- times a blur is repeated
local RIM_STRENGTH = 4 -- from this one on a small glow has no soft edge to speak of
local RIM_RADIUS   = 4 -- pixels

local BLUR_CODE = [[
uniform vec2 direction; // one step, in texture coordinates
uniform float radius;   // steps to each side

vec4 effect(vec4 unused, Image picture, vec2 place, vec2 unusedScreen) {
    vec4 sum = Texel(picture, place);
    float weight = 1.0;
    for (int i = 1; i <= 32; i++) { // MAX_TAPS
        float w = clamp(radius - float(i - 1), 0.0, 1.0); // the last one counts in part
        if (w <= 0.0) {
            break;
        }
        sum += (Texel(picture, place + direction * float(i))
              + Texel(picture, place - direction * float(i))) * w;
        weight += 2.0 * w;
    }
    return sum / weight;
}
]]

local GLOW_CODE = [[
uniform Image soft;    // the object, blurred
uniform vec4 tint;     // straight color of the glow
uniform float strength;
uniform vec2 offset;   // where a shadow falls, in texture coordinates
uniform float inner;    // the glow is inside the object, and not around it
uniform float knockout; // the object is cut out of what is seen
uniform float hidden;   // only the glow

vec4 effect(vec4 unused, Image picture, vec2 place, vec2 unusedScreen) {
    vec4 object = Texel(picture, place);
    float alpha = Texel(soft, place - offset).a;
    if (inner > 0.5) {
        alpha = 1.0 - alpha;
    }
    float amount = clamp(alpha * strength, 0.0, 1.0) * tint.a;
    vec4 glow = vec4(tint.rgb * amount, amount);

    // inside, the glow is over the object
    if (inner > 0.5) {
        glow *= object.a;
        if (knockout > 0.5 || hidden > 0.5) {
            return glow;
        }
        return glow + object * (1.0 - glow.a);
    }

    // around, it is under it
    if (knockout > 0.5) {
        return glow * (1.0 - object.a);
    }
    if (hidden > 0.5) {
        return glow;
    }
    return object + glow * (1.0 - object.a);
}
]]

local blurShader, glowShader

-- Canvases nobody uses, by their size: see shelfOf. `least` is how few there were in one of them
-- since the last trim.
local shelves = {}

local shelfOf, drawnOf, softOf, glowing, blurred, blurredAlong, drawnWith

-- The `filters` of a node for those of a file (see SwfFilters.read), nil for nil. The answer is
-- kept on the list, and is the same table each time: a timeline places the same filters again and
-- again, and who draws the node compares the tables to know whether they changed.
function FilterPass.ofFile(filters)
    if not filters then
        return nil
    end
    local drawn = filters.drawn
    if not drawn then
        drawn = {}
        for _, filter in ipairs(filters) do
            drawn[#drawn + 1] = drawnOf(filter) -- nil adds nothing
        end
        filters.drawn = drawn
    end
    return drawn
end

-- How a blur is drawn: nil when it changes nothing, as one of a pixel or less.
function FilterPass.blur(blurX, blurY, quality)
    quality = math.min(MAX_QUALITY, quality)
    if quality < 1 or (blurX <= 1 and blurY <= 1) then
        return nil
    end
    return { soft = { isBlur = true, blurX = blurX, blurY = blurY, quality = quality } }
end

-- How a glow or a shadow is drawn: a rim when it is an outline, or else soft; nil when it shows
-- nothing. It keeps the table `values`, and limits its quality.
function FilterPass.glow(values)
    local color = values.color
    if values.strength <= 0 or color[4] <= 0 then
        return nil
    end
    values.quality = math.min(MAX_QUALITY, math.max(1, values.quality))

    -- an outline goes evenly around the object, and is thin and strong
    local isAround = (values.distance or 0) == 0 and not values.inner and not values.knockout
        and not values.hideObject
    local radius = math.max(values.blurX, values.blurY) / 2
    local isThin = radius > 0 and radius <= RIM_RADIUS
    if isAround and isThin and values.strength >= RIM_STRENGTH then
        -- it is soft only when something else already needs a picture: see BatchCompiler
        return { rim = { radius = radius, color = Color.flat(unpack(color)) } }
    end
    return { soft = values }
end

function FilterPass.rounded(size)
    return math.ceil(size / GRAIN) * GRAIN
end

-- A canvas of that size, empty or not. Give it back with FilterPass.give.
function FilterPass.take(width, height, msaa)
    msaa = msaa or 0
    local shelf = shelfOf(width, height, msaa)
    local count = #shelf
    if count > 0 then
        local canvas = shelf[count]
        shelf[count] = nil
        shelf.least = math.min(shelf.least, count - 1)
        return canvas
    end
    shelf.least = 0
    local canvas = love.graphics.newCanvas(width, height, { msaa = msaa, dpiscale = 1 })
    canvas:setFilter("linear", "linear")
    return canvas
end

function FilterPass.give(canvas)
    local width, height = canvas:getDimensions()
    local shelf = shelfOf(width, height, canvas:getMSAA())
    shelf[#shelf + 1] = canvas
end

-- Lets go of the canvases that nobody took since the last call.
function FilterPass.trim()
    for key, shelf in pairs(shelves) do
        for _ = 1, shelf.least do
            table.remove(shelf):release()
        end
        shelf.least = #shelf
        if #shelf == 0 then
            shelves[key] = nil
        end
    end
end

function shelfOf(width, height, msaa)
    local key = (width * MAX_SIDE + height) * MAX_SIDE + msaa
    local shelf = shelves[key]
    if not shelf then
        shelf = { least = 0 }
        shelves[key] = shelf
    end
    return shelf
end

-- How far from the object its filters can paint, in pixels, with `scale` pixels to one of the
-- stage.
function FilterPass.reach(filters, scale)
    local x, y = 0, 0
    for i = 1, #filters do
        local soft = softOf(filters[i])
        if soft and not soft.inner then
            local far = (soft.distance or 0) * scale
            x = x + soft.blurX * scale / 2 * soft.quality + far
            y = y + soft.blurY * scale / 2 * soft.quality + far
        end
    end
    return math.ceil(x) + 2, math.ceil(y) + 2
end

-- Applies the soft filters of the list to `source`, one after the other. Answers the canvas with
-- the result, which can be `source` itself; the others, `source` included, are given back.
function FilterPass.apply(source, filters, scale)
    if not blurShader then
        blurShader = love.graphics.newShader(BLUR_CODE)
        glowShader = love.graphics.newShader(GLOW_CODE)
    end

    love.graphics.push("all")
    love.graphics.reset()
    love.graphics.setBlendMode("replace", "premultiplied")
    local picture = source
    for i = 1, #filters do
        local soft = softOf(filters[i])
        if soft and soft.isBlur then
            picture = blurred(picture, soft, scale, true)
        elseif soft then
            picture = glowing(picture, soft, scale)
        end
    end
    love.graphics.pop()
    return picture
end

function drawnOf(filter)
    if filter.blur then
        return FilterPass.blur(filter.blur.blurX, filter.blur.blurY, filter.blur.quality)
    end
    if filter.glow then
        return FilterPass.glow(filter.glow)
    end
    return filter -- a color matrix
end

-- What a filter does on a picture, nil for the color matrices, which were applied when it
-- was drawn. A hard glow is one more glow here.
function softOf(filter)
    local rim = filter.rim
    if filter.soft or not rim then
        return filter.soft
    end
    local color = rim.color
    return {
        color = { color[5], color[10], color[15], color[19] }, -- see Color.flat
        blurX = rim.radius * 2, blurY = rim.radius * 2, strength = 8, quality = 1,
    }
end

-- A canvas with the glow or the shadow of `picture`, and the picture itself when it is to be seen.
-- `picture` is given back.
function glowing(picture, soft, scale)
    local width, height = picture:getDimensions()
    local aura = blurred(picture, soft, scale, false)
    local angle, far = soft.angle or 0, (soft.distance or 0) * scale
    local color = soft.color
    glowShader:send("soft", aura)
    glowShader:send("tint", { color[1], color[2], color[3], color[4] })
    glowShader:send("strength", soft.strength)
    glowShader:send("offset", { math.cos(angle) * far / width, math.sin(angle) * far / height })
    glowShader:send("inner", soft.inner and 1 or 0)
    glowShader:send("knockout", soft.knockout and 1 or 0)
    glowShader:send("hidden", soft.hideObject and 1 or 0)
    local result = drawnWith(glowShader, picture)
    FilterPass.give(picture)
    if aura ~= picture then
        FilterPass.give(aura)
    end
    return result
end

-- A canvas with the blur of `picture`, or `picture` itself when the blur is less than a pixel. With
-- `isOwned` the picture is not needed any more: it is given back as soon as it is read, for the
-- next pass to use.
function blurred(picture, soft, scale, isOwned)
    local radiusX, radiusY = (soft.blurX * scale - 1) / 2, (soft.blurY * scale - 1) / 2
    local current = picture
    for pass = 1, soft.quality * 2 do
        -- across and then down, each time
        local isAcross = pass % 2 == 1
        local before = current
        if isAcross and radiusX > 0 then
            current = blurredAlong(before, radiusX, 1, 0)
        elseif not isAcross and radiusY > 0 then
            current = blurredAlong(before, radiusY, 0, 1)
        end
        if current ~= before and (before ~= picture or isOwned) then
            FilterPass.give(before)
        end
    end
    return current
end

-- The blur in one direction, `dx`, `dy` (a pixel that way), by `radius` pixels to each side.
function blurredAlong(picture, radius, dx, dy)
    local width, height = picture:getDimensions()
    local step = math.max(1, radius / MAX_TAPS)
    blurShader:send("radius", radius / step)
    blurShader:send("direction", { step * dx / width, step * dy / height })
    return drawnWith(blurShader, picture)
end

-- `picture` drawn with a shader on a canvas of its size.
function drawnWith(shader, picture)
    local width, height = picture:getDimensions()
    local result = FilterPass.take(width, height)
    love.graphics.setCanvas(result)
    love.graphics.setShader(shader)
    love.graphics.draw(picture)
    love.graphics.setCanvas()
    return result
end

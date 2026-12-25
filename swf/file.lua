-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A loaded SWF: its header, the characters it defines (shapes, sprites, bitmaps...) and its main
-- timeline. Loading only finds where each character is: they are read when first needed, and kept.
-- Reference: SWF File Format Specification 19, chapter 2, "SWF Structure Summary", and appendix B,
-- "Reverse index of tag values" (https://open-flash.github.io/mirrors/swf-spec-19.pdf)
File = Object:extend()

local EXPORT_ASSETS = 56 -- the same list as SYMBOL_CLASS, in older files
local DO_ABC_OLD    = 72 -- without the flags and the name DO_ABC has in front
local SYMBOL_CLASS  = 76
local SCALING_GRID  = 78
local DO_ABC        = 82

-- Tag that defines a character -> its kind.
local KINDS = {
    [2]  = "shape",  -- DefineShape
    [22] = "shape",  -- DefineShape2
    [32] = "shape",  -- DefineShape3
    [83] = "shape",  -- DefineShape4
    [46] = "morph",  -- DefineMorphShape
    [84] = "morph",  -- DefineMorphShape2
    [39] = "sprite", -- DefineSprite
    [34] = "button", -- DefineButton2
    [11] = "text",   -- DefineText
    [33] = "text",   -- DefineText2
    [37] = "edit",   -- DefineEditText
    [10] = "font",   -- DefineFont
    [48] = "font",   -- DefineFont2
    [75] = "font",   -- DefineFont3
    [14] = "sound",  -- DefineSound
    [20] = "bitmap", -- DefineBitsLossless
    [21] = "bitmap", -- DefineBitsJPEG2
    [35] = "bitmap", -- DefineBitsJPEG3
    [36] = "bitmap", -- DefineBitsLossless2
    [90] = "bitmap", -- DefineBitsJPEG4
}

-- A morph shape is drawn as one of RATIO_STEPS + 1 shapes, from step 0 (its start) to RATIO_STEPS
-- (its end), each with an id of its own: character id + MORPHED * (step + 1). Character ids are 16
-- bits, so these never meet them.
local MORPHED = 65536
local RATIO_STEPS = 256

local splitDrawnId, tagBytes, readSymbols, readSprite, readBounds

-- `body`, if given, is what Inflate.body makes of `bytes`.
function File:new(bytes, body)
    -- the md5 of the bytes, set by who opens the file (player/net/movieloader.lua): PaintAtlas
    -- names the bitmaps of the file by it
    self.key = nil

    self.version = bytes:byte(4) -- of the player it was made for
    self.body = body or assert(Inflate.body(bytes), "unsupported swf (" .. bytes:sub(1, 3) .. ")")

    -- found while the root timeline is read, see File:define
    self.chars = {}      -- id -> { kind, type, pos, len }: the type of its tag and where it is
    self.symbols = {}    -- exported name -> character id (SymbolClass)
    self.classNames = {} -- character id -> the same name; 0 is the main timeline
    self.grids = {}      -- id of a sprite -> { x0, y0, x1, y1 }, its scale9Grid
    self.abcTags = {}    -- where the bytecode is: { { pos, len, named } }
    self.background = nil -- { r, g, b, a }, when the file says it

    -- made on demand, by id; false for what does not exist
    self.sprites = {}
    self.buttons = {}
    self.edits = {}
    self.boxes = {}
    self.fontTags = nil

    local reader = Reader(self.body)
    self.bounds = reader:rect()
    self.frameRate = reader:ufixed8()
    reader:u16() -- frame count
    self.root = Tags.timeline(self, reader, #self.body + 1, true)
end

-- Called by the root timeline (swf/tags.lua) for each tag that is not about its frames.
function File:define(tagType, pos, len)
    if tagType == DO_ABC or tagType == DO_ABC_OLD then
        self.abcTags[#self.abcTags + 1] = { pos = pos, len = len, named = tagType == DO_ABC }
        return
    end
    if tagType == SYMBOL_CLASS or tagType == EXPORT_ASSETS then
        readSymbols(self, pos)
        return
    end
    if tagType == SCALING_GRID then
        local reader = Reader(self.body, pos)
        self.grids[reader:u16()] = reader:rect()
        return
    end

    local kind = KINDS[tagType]
    if kind then
        local id = Reader(self.body, pos):u16()
        self.chars[id] = { kind = kind, type = tagType, pos = pos, len = len }
    end
end

-- The id of what is drawn for character `id` placed with `ratio`: the id itself, or for a morph
-- shape the one of its step. File:shapeTag and File:shapeBounds take both.
function File:drawnId(id, ratio)
    local char = id and self.chars[id]
    if not char or char.kind ~= "morph" then
        return id
    end
    local step = math.floor((ratio or 0) * RATIO_STEPS + 0.5)
    return id + MORPHED * (step + 1)
end

-- What a worker needs to make shape or static text `id` on its own: the bytes of its tag, the type
-- of the tag, the ratio (only for a step of a morph shape) and the fonts (only for a text, see
-- File:fonts). Nil when there is no such shape.
function File:shapeTag(id)
    local charId, ratio = splitDrawnId(id)
    local char = self.chars[charId]
    if not char then
        return nil
    end

    -- only a step of a morph shape has a ratio
    if ratio then
        if char.kind == "morph" then
            return tagBytes(self, char), char.type, ratio
        end
    elseif char.kind == "text" then
        return tagBytes(self, char), char.type, nil, self:fonts()
    elseif char.kind == "shape" then
        return tagBytes(self, char), char.type
    end
    return nil
end

-- What static text `id` says.
function File:staticText(id)
    local char = self.chars[id]
    return SwfText.read(tagBytes(self, char), char.type, self:fonts())
end

-- The box { x0, y0, x1, y1 } of shape or text `id`, read from the head of its tag: it does not
-- need the outline.
function File:shapeBounds(id)
    local box = self.boxes[id]
    if box == nil then
        box = readBounds(self, id) or false
        self.boxes[id] = box
    end
    return box or nil
end

-- All the fonts of the file, as a worker takes them: font id -> { bytes, type }.
function File:fonts()
    if not self.fontTags then
        self.fontTags = {}
        for id, char in pairs(self.chars) do
            if char.kind == "font" then
                self.fontTags[id] = { bytes = tagBytes(self, char), type = char.type }
            end
        end
    end
    return self.fontTags
end

-- A new love Image, for the caller to release. Nil when it is not a bitmap or can not be read.
function File:bitmap(id)
    local char = self.chars[id]
    if not char or char.kind ~= "bitmap" then
        return nil
    end
    return SwfBitmap.load(tagBytes(self, char), char.type)
end

-- Sound `id` as SwfSound.read gives it. Nil when it is not a sound.
function File:sound(id)
    local char = self.chars[id]
    if not char or char.kind ~= "sound" then
        return nil
    end
    return SwfSound.read(tagBytes(self, char))
end

-- The timeline of a sprite, or nil.
function File:sprite(id)
    local sprite = self.sprites[id]
    if sprite == nil then
        sprite = readSprite(self, id) or false
        self.sprites[id] = sprite
    end
    return sprite or nil
end

-- The states of a button (swf/button.lua), or nil.
function File:button(id)
    local button = self.buttons[id]
    if not button then
        local char = self.chars[id]
        if not char or char.kind ~= "button" then
            return nil
        end
        button = SwfButton.read(Reader(self.body, char.pos))
        self.buttons[id] = button
    end
    return button
end

-- What a text field starts with (swf/edittext.lua), or nil.
function File:editText(id)
    local text = self.edits[id]
    if not text then
        local char = self.chars[id]
        if not char or char.kind ~= "edit" then
            return nil
        end
        text = SwfEditText.read(Reader(self.body, char.pos))
        self.edits[id] = text
    end
    return text
end

-- The operations of `frame` of one of its timelines (see Timeline:displayList).
function File:frameOps(frame)
    return Tags.frameOps(self, frame)
end

-- The character id in a drawn id, and the ratio of its step (nil when it is not a morph shape).
function splitDrawnId(id)
    if id < MORPHED then
        return id, nil
    end
    local step = math.floor(id / MORPHED) - 1
    return id % MORPHED, step / RATIO_STEPS
end

function tagBytes(file, char)
    return file.body:sub(char.pos, char.pos + char.len - 1)
end

function readSymbols(file, pos)
    local reader = Reader(file.body, pos)
    for _ = 1, reader:u16() do
        local id = reader:u16()
        local name = reader:string()
        file.symbols[name] = id
        file.classNames[id] = name
    end
end

function readSprite(file, id)
    local char = file.chars[id]
    if not char or char.kind ~= "sprite" then
        return nil
    end
    local reader = Reader(file.body, char.pos)
    reader:u16() -- id
    reader:u16() -- frame count
    return Tags.timeline(file, reader, char.pos + char.len, false)
end

function readBounds(file, id)
    local charId, ratio = splitDrawnId(id)
    local char = file.chars[charId]
    if not char then
        return nil
    end

    -- the bounds come right after the id, and a morph shape has those of its start and of its end
    local reader = Reader(file.body, char.pos + 2)
    if ratio then
        return SwfMorph.bounds(reader:rect(), reader:rect(), ratio)
    end
    if char.kind == "shape" or char.kind == "text" or char.kind == "edit" then
        return reader:rect()
    end
    return nil
end

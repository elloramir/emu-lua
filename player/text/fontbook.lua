-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The fonts a text can be written with: the embedded ones of every file that was loaded, found by
-- name and style. There are no fonts of the system here: a name that no file has, or a letter that
-- its font lacks, comes from an embedded Arial, when some file has one.
FontBook = {}

local FALLBACK = "arial"
-- Names that stand for whatever font of the system has that look.
local GENERIC = { _sans = true, _typewriter = true, _serif = true }

-- The keys are made of a name and a style, see keyOf.
local entries = {} -- key -> { bytes, kind, count }: of the fonts for it, the one with more glyphs
local faces = {} -- key -> FontFace
local empty -- a face without letters
local seen = setmetatable({}, { __mode = "k" }) -- files already read

local addFont, glyphCount, findFace, emptyFace, splitName, keyOf

-- Adds the fonts of a file.
function FontBook.addFile(file)
    if seen[file] then
        return
    end
    seen[file] = true
    for _, tag in pairs(file:fonts()) do
        addFont(tag)
    end
end

-- The face for a name and a style, whatever they are: with the same name if there is one, and as
-- much of the style as it has.
function FontBook.find(name, isBold, isItalic)
    local base, nameBold, nameItalic = splitName(name or FALLBACK)
    isBold, isItalic = isBold or nameBold, isItalic or nameItalic
    return findFace(base, isBold, isItalic) or findFace(base, false, isItalic)
        or findFace(base, isBold, false) or findFace(base, false, false)
        or findFace(FALLBACK, isBold, isItalic) or findFace(FALLBACK, isBold, false)
        or findFace(FALLBACK, false, false) or emptyFace()
end

-- The face for the letters that another one of that style lacks.
function FontBook.fallback(isBold, isItalic)
    return FontBook.find(FALLBACK, isBold, isItalic)
end

-- The name, and whether it is bold and italic, of font `id` of a file: what a text field has.
function FontBook.styleOf(file, id)
    local tag = file:fonts()[id]
    if not tag then
        return nil, false, false
    end
    local name = SwfFont.name(tag.bytes, tag.type)
    local isBold, isItalic = SwfFont.style(tag.bytes)
    return name, isBold, isItalic
end

-- `tag` is { bytes, type }.
function addFont(tag)
    local name = SwfFont.name(tag.bytes, tag.type)
    local count = name and glyphCount(tag) or 0
    if count == 0 then
        return
    end
    local isBold, isItalic = SwfFont.style(tag.bytes)
    local base, nameBold, nameItalic = splitName(name)
    local key = keyOf(base, isBold or nameBold, isItalic or nameItalic)
    local known = entries[key]
    if not known or known.count < count then
        entries[key] = { bytes = tag.bytes, kind = tag.type, count = count }
        faces[key] = nil
    end
end

-- 0 for a font that does not say which letter each glyph is.
function glyphCount(tag)
    local font = SwfFont.read(tag.bytes, tag.type)
    return font and font.codesAt and #font.offsets or 0
end

-- For before any file is there.
function emptyFace()
    empty = empty or FontFace(nil)
    return empty
end

-- The face of exactly that name and style, nil when no file has it.
function findFace(base, isBold, isItalic)
    local key = keyOf(base, isBold, isItalic)
    local face = faces[key]
    if not face and entries[key] then
        face = FontFace(entries[key], isBold, isItalic)
        faces[key] = face
    end
    return face
end

-- "Arial Bold" -> "arial", true, false: the name in small letters, and the style that was in it.
function splitName(name)
    local base = name:lower():gsub("_%d+pt_st$", "")
    if GENERIC[base] then
        return FALLBACK, false, false
    end
    local isBold, isItalic = false, false
    local shorter = base:match("^(.-)%s+italic$")
    if shorter then
        base, isItalic = shorter, true
    end
    shorter = base:match("^(.-)%s+bold$")
    if shorter then
        base, isBold = shorter, true
    end
    return base, isBold, isItalic
end

-- "arial", true, false -> "arial|b".
function keyOf(base, isBold, isItalic)
    local bold = isBold and "b" or ""
    local italic = isItalic and "i" or ""
    return base .. "|" .. bold .. italic
end

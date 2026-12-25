-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Makes the nodes of the characters of a SWF, by their kind.
Symbol = {}

local makers = {} -- kind of the character -> function(movie, id, ratio) that makes its node

-- The node of character `id`, nil when it is not something that shows. Its children are not there
-- until its `start` is called, by who puts it somewhere.
function Symbol.instantiate(movie, id, ratio)
    local char = movie.file.chars[id]
    local maker = char and makers[char.kind]
    if not maker then
        return nil
    end
    local node = maker(movie, id, ratio)
    node.class = movie:classOf(id)
    return node
end

function makers.shape(movie, id, ratio)
    return GraphicShape(movie, id, ratio)
end

makers.morph = makers.shape
makers.text = makers.shape

function makers.sprite(movie, id)
    return MovieClip(movie, movie.file:sprite(id), id)
end

function makers.button(movie, id)
    return SimpleButton(movie, id)
end

function makers.edit(movie, id)
    return TextField(movie, id)
end

function makers.bitmap(movie, id)
    return Bitmap(movie, id)
end

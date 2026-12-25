-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Links the nodes of the display list (flash/display/) to the objects that a script knows them by.
-- An object has its node in `__node`, and a node its object in `script`, made when its class or a
-- script needs it: a clip without a class of its own is only a node until then.
Script = {}

local rawget, rawset = rawget, rawset

local NULL = AVMValues.NULL

-- kind of node -> the class of its object, for a node that a file linked to no class
local BASES = {
    object    = "Shape",
    shape     = "Shape",
    drawing   = "Shape",
    container = "Sprite",
    clip      = "MovieClip",
    button    = "SimpleButton",
    text      = "TextField",
    bitmap    = "Bitmap",
    loader    = "Loader",
    stage     = "Stage",
}

-- kind of character -> the same, for what a file places as a shape and is more than that
local BASES_OF_SHAPES = { text = "StaticText" }

local adopted = nil -- the node whose object is being made

local make, baseOf, classNameOf, fireOnStage, dropWritten

-- The object of a node, null for no node.
function Script.of(node)
    if not node then
        return NULL
    end
    return node.script or make(node)
end

-- The node of an object, nil when it has none (null included).
function Script.node(object)
    if object == nil or object == NULL then
        return nil
    end
    return rawget(object, "__node")
end

-- The `allocate` of DisplayObject and of all that extend it (see AVMClass.define). The object gets
-- the node that is waiting for one, or a new node when a script says `new`.
function Script.allocate(object, traits)
    local node = adopted
    local isNew = node == nil
    adopted = nil
    if isNew then
        node = traits.newNode(traits)
        node.isOfScript = true
    end

    rawset(object, "__node", node)
    node.script = object
    if isNew then
        Player.adopt(node) -- it has no parent to give it its frames
    end
end

-- The new node for an object of `traits`: what its class is linked to in a file, or what
-- `makeEmpty` gives.
function Script.nodeFor(traits, makeEmpty)
    local symbol = Movie.symbolOf(traits)
    local node = symbol and Symbol.instantiate(symbol.movie, symbol.id)
    if not node then
        return makeEmpty()
    end
    node.class = traits.class
    if node.start then
        node:start()
    end
    return node
end

-- `child` was just placed by the timeline of `parent`.
function Script.onPlaced(parent, child)
    dropWritten(parent, child.name)
    if child.class then
        child:markUp("hasNew")
    end
end

-- `child` is about to leave its parent.
function Script.onRemoved(child)
    if child.script then
        Events.fire(child.script, "Event", "removed", true)
    end
    if child.wantsStage and child:isOnStage() then
        fireOnStage(child, "removedFromStage")
    end
end

-- The timeline of `parent` took `child` out: the field with its name is null again.
function Script.clearField(parent, child)
    local object = parent.script
    if object and child.name and rawget(object, child.name) == child.script then
        rawset(object, child.name, nil)
    end
end

-- A script takes `child` out of `parent`: unlike the timeline, it leaves the field with its name as
-- it was, until the timeline places another one there.
function Script.keepField(parent, child)
    if parent.script and child.name and parent.placed and parent:placed(child.name) == child then
        rawset(parent.script, child.name, Script.of(child))
    end
end

-- `child` just entered its parent.
function Script.onAdded(child)
    if child.script then
        Events.fire(child.script, "Event", "added", true)
    end
    if child.wantsStage and child:isOnStage() then
        fireOnStage(child, "addedToStage")
    end
end

function make(node)
    local traits = AVMClass.traitsOf(node.class or baseOf(node))
    -- a file can link a class of one kind to a character of another, and the node is what counts:
    -- a clip whose class extends Sprite is still a clip, but it stands still
    if traits.kindOfNode == "container" and node.kind == "clip" then
        node:setPlaying(false)
    end

    adopted = node
    local object = AVMClass.allocate(traits)
    adopted = nil
    AVMRuntime.run(traits.init, object)

    -- it was in its place before it had an object to tell: it hears of it now, with the listeners
    -- that its constructor added. One without a class of its own has none yet.
    if node.class and node.parent then
        Script.onAdded(node)
    end
    return object
end

function baseOf(node)
    local name = classNameOf(node)
    return AVMNatives.package("flash.display")[name] or AVMNatives.package("flash.text")[name]
end

function classNameOf(node)
    local char = node.kind == "shape" and node.file.chars[node.character]
    return char and BASES_OF_SHAPES[char.kind] or BASES[node.kind]
end

-- To every object that listens, from the top down.
function fireOnStage(node, type)
    if node.script then
        Events.fire(node.script, "Event", type, false)
    end
    for _, child in ipairs(node.children or {}) do
        if child.wantsStage then
            fireOnStage(child, type)
        end
    end
end

-- A field that a script wrote does not hide a child of the same name.
function dropWritten(parent, name)
    local object = parent.script
    if object and name and rawget(object, name) ~= nil then
        rawset(object, name, nil)
    end
end

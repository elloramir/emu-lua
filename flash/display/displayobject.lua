-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.DisplayObject: everything that can be on the stage. First the node, which the
-- player and the renderer see, and then the object that a script has of it.
--
-- The display list is a tree of nodes. A node has its object in `script`, made when a class or a
-- script asks for it: most of the thousands of shapes and clips of a map never have one. The object
-- has the node in `__node`, and keeps almost nothing of its own: what a script reads and writes is
-- of the node.
--
-- The position, the size and the boxes of a node, and the ways between the coordinates of two of
-- them, are in player/display/nodeplace.lua: more methods of the same DisplayObject.
-- References: https://github.com/ruffle-rs/ruffle/blob/master/core/src/display_object.rs and
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/DisplayObject.html
DisplayObject = Object:extend()

DisplayObject.kind = "object"

-- Fields that are not in the constructor: nil until who writes them needs them.
--   placement    what the timeline of the parent last said of it. Written by MovieClip
--   born         frame of the timeline that placed it, nil for the ones placed by a script
--   isRoot       it is the main timeline of a file. Written by MovieLoader
--   info         the LoaderInfo of the file it is the content of, an object of a script
--   isNameless   its name was made up here: see the getter
--   colorKept    its last color matrix and what it was made of. Written by BatchCompiler
--   rimColorKept the same, in an outline
--   plainRevision, kept, rimKept   whether there is nothing but shapes in it, and its Fragment,
--                also in an outline. Written by BatchCompiler
--   sliced       a shape cut for the scale9Grid of its parent. Written by ScaleGrid
--   projection   the PerspectiveProjection of its Transform, as a table. Written by Transform
--   doubleClickEnabled   see InteractiveObject. Read by Input
--   isBatch      it is drawn with a Batch of its own (Renderer): what changes in it does not
--                have the ones above compiled again
--   isHot, heat, compiledRevision, instanceCount   how much it changes and how big it is, to give
--                it that Batch. Written by BatchCompiler
-- and marks that go up the tree, so that a walk skips the branches without them (see markUp):
--   hasClips     something here plays
--   hasButton    there is a button here, which takes the pointer out of its box too
--   hasNew       something here has a class whose object is not made yet
--   hasScripts   something here has a frame script to run
--   wantsStage   something here listens to entering or leaving the stage

local MARKS = { "hasButton", "hasClips", "hasNew", "hasScripts", "wantsStage" }

local IDENTITY = { a = 1, b = 0, c = 0, d = 1, tx = 0, ty = 0 }
local NO_CHANGE = { 1, 1, 1, 1, 0, 0, 0, 0 } -- a color transform

local rawget, rawset = rawget, rawset

local NULL = AVMValues.NULL
local number = AVMValues.number

local geom = AVMNatives.package("flash.geom")

-- The tick of the stage being played, and what moved in it and in the one before: what the renderer
-- draws on its way from one place to the other.
--
-- The lists are weak, with holes where a node went away, and `count`, the last place used: a clip
-- that nobody refers to plays until it is collected, and moves something in every tick. Kept here
-- it would never be.
local tick = 0
local changes = 0 -- goes up when anything in any tree changes, and in each tick
local WEAK = { __mode = "v" }
local moving = setmetatable({ count = 0 }, WEAK)
local moved = setmetatable({ count = 0 }, WEAK)

local serial = 0 -- for the names of the nodes without one

function DisplayObject:new(movie, id)
    self.movie = movie -- the Movie it is of, nil for what a script made
    self.file = movie and movie.file
    self.id = id -- character of `file`, nil for the same reason
    self.parent = nil
    self.depth = 0
    self.name = nil
    self.script = nil
    self.class = nil -- the class object linked to its character, nil for none

    self.matrix = IDENTITY
    self.turn = nil -- { rotation, scaleX, scaleY, skew } of the matrix, nil when not known
    self.before = nil -- its matrix in the tick before, when it moved in this one
    self.movedAt = nil -- the last tick it moved in, and the one it was made or placed in
    self.madeAt = tick

    self.colorTransform = nil -- 4 factors, then 4 offsets from 0 to 1
    self.blend = nil
    self.filters = nil
    self.clipDepth = nil -- of a mask of the timeline: it covers the depths up to this one
    self.mask = nil -- the node that masks this one, and the one this masks
    self.maskee = nil
    self.scrollRect = nil -- { x, y, width, height }
    self.scale9Grid = nil -- { x0, y0, x1, y1 }: see render/scalegrid.lua
    self.visible = true

    self.isOfScript = false -- made or put there by a script: the timeline leaves it alone
    self.isMoved = false -- a script moved it: the timeline does not anymore
    self.skipsFrame = false

    self.mouseEnabled = true
    self.revision = 0 -- goes up when what it shows changes
    self.box = nil -- its bounds { x0, y0, x1, y1 }, false for empty, nil when not known
end

-- Called by the player at the start of each tick: what did not move again stands still.
function DisplayObject.nextTick()
    tick = tick + 1
    changes = changes + 1
    moving, moved = moved, moving
    for i = moving.count, 1, -1 do
        moving[i] = nil
    end
    moving.count = 0
end

-- A number that is the same while nothing changes.
function DisplayObject.changes()
    return changes
end

-- Called at the end of it.
function DisplayObject.settle()
    for i = 1, moved.count do
        local node = moved[i]
        if node and node.movedAt ~= tick and node.before then
            node.before = nil
            node:redrawParent()
        end
    end
end

-- `matrix` is a table { a, b, c, d, tx, ty } that is never written on: a timeline shares its own,
-- and a move makes another.
function DisplayObject:setMatrix(matrix)
    if self.matrix == matrix then
        return
    end
    -- two moves in one tick are one for the eye, and what was just made comes from nowhere
    if self.movedAt ~= tick and self.madeAt ~= tick then
        self.before = self.matrix
        self.movedAt = tick
        moving.count = moving.count + 1
        moving[moving.count] = self
    end
    self.matrix = matrix
    self.turn = nil
    if self.parent then
        self.parent:changed()
    end
end

-- It goes somewhere else, without a way in between to be drawn on.
function DisplayObject:cut()
    self.before = nil
    self.madeAt = tick
end

-- `colorTransform` is what the red, green, blue and alpha are multiplied by, and then what is added
-- to each, from 0 to 1. Nil for no change.
function DisplayObject:setColor(colorTransform)
    self.colorTransform = colorTransform
    self:redrawParent()
end

-- What it shows is not the same: neither are its bounds, nor what is above it.
function DisplayObject:changed()
    self:redraw()
    local node = self
    while node and node.box ~= nil do
        node.box = nil
        node = node.parent
    end
end

-- The same when the bounds did not change.
function DisplayObject:redraw()
    changes = changes + 1
    local node = self
    while node do
        node.revision = node.revision + 1
        if node.isBatch then
            return
        end
        node = node.parent
    end
end

-- All that is here looks like another thing now, though no object changed.
function DisplayObject:redrawTree()
    changes = changes + 1
    self.revision = self.revision + 1
    for _, child in ipairs(self.children or {}) do
        child:redrawTree()
    end
end

function DisplayObject:redrawParent()
    if self.parent then
        self.parent:redraw()
    end
end

-- Sets one of the marks here and above. Where it is already set, so it is in all that is above.
function DisplayObject:markUp(mark)
    local node = self
    while node and not node[mark] do
        node[mark] = true
        node = node.parent
    end
end

-- Hands its marks to the parent that just took it in.
function DisplayObject:passMarks(parent)
    for _, mark in ipairs(MARKS) do
        if self[mark] then
            parent:markUp(mark)
        end
    end
end

function DisplayObject:isOnStage()
    return self:stage() ~= nil
end

-- The stage it is on, nil for none.
function DisplayObject:stage()
    local node = self
    while node do
        if node.kind == "stage" then
            return node
        end
        node = node.parent
    end
    return nil
end

-- From here on it belongs to the script: no timeline knows it any more.
function DisplayObject:leaveTimeline()
    self.isOfScript = true
    self.placement = nil
    self.born = nil
    self.depth = 0
end

-- Neither NaN nor an infinity.
function DisplayObject.isNumber(value)
    return value == value and value ~= math.huge and value ~= -math.huge
end

-- What the scripts see. Many of the names are of methods of the node too: here `width` is a
-- property, read from node:width().

local methods, getters, setters = {}, {}, {}

local init, newNode, placedChild, rootOf

-- Place, turn and size. From the first of these a script writes, `isMoved` tells the timeline to
-- leave the object where it is.
--
-- The x and y of a text field are of the corner of its box, which can be away from the 0, 0 of its
-- coordinates; those of the others are of their 0, 0.

function getters.x(this)
    local node = rawget(this, "__node")
    local m = node.matrix
    if node.kind == "text" then
        node:bounds() -- one that sizes itself only knows its box after it has its lines
        return m.tx + node.x0 * m.a
    end
    return m.tx
end

function setters.x(this, value)
    local node = rawget(this, "__node")
    value = number(value)
    node.isMoved = true
    if node.kind == "text" then
        value = value - node.x0 * node.matrix.a
    end
    node:setPosition(value, node.matrix.ty)
end

function getters.y(this)
    local node = rawget(this, "__node")
    local m = node.matrix
    if node.kind == "text" then
        -- no bounds() as in x: a field that sizes itself grows down, and its top stays
        return m.ty + node.y0 * m.d
    end
    return m.ty
end

function setters.y(this, value)
    local node = rawget(this, "__node")
    value = number(value)
    node.isMoved = true
    if node.kind == "text" then
        value = value - node.y0 * node.matrix.d
    end
    node:setPosition(node.matrix.tx, value)
end

-- z is only kept: nothing is drawn with perspective.
function getters.z(this)
    return rawget(this, "__z") or 0
end

function setters.z(this, value)
    rawset(this, "__z", number(value))
end

function getters.rotation(this)
    return rawget(this, "__node"):rotation()
end

function setters.rotation(this, value)
    local node = rawget(this, "__node")
    node.isMoved = true
    node:setRotation(number(value))
end

getters.rotationZ = getters.rotation

function setters.rotationZ(this, value)
    this.rotation = value
end

function getters.scaleX(this)
    return rawget(this, "__node"):scaleX()
end

function setters.scaleX(this, value)
    local node = rawget(this, "__node")
    node.isMoved = true
    node:setScale(number(value), node:scaleY())
end

function getters.scaleY(this)
    return rawget(this, "__node"):scaleY()
end

function setters.scaleY(this, value)
    local node = rawget(this, "__node")
    node.isMoved = true
    node:setScale(node:scaleX(), number(value))
end

function getters.width(this)
    return rawget(this, "__node"):width()
end

-- NaN and negative sizes change nothing.
function setters.width(this, value)
    local node = rawget(this, "__node")
    value = number(value)
    if value >= 0 then
        node.isMoved = true
        node:setWidth(value)
    end
end

function getters.height(this)
    return rawget(this, "__node"):height()
end

function setters.height(this, value)
    local node = rawget(this, "__node")
    value = number(value)
    if value >= 0 then
        node.isMoved = true
        node:setHeight(value)
    end
end

function getters.transform(this)
    return AVMClass.construct(geom.Transform, this)
end

-- Takes a copy of what the object of another Transform has.
function setters.transform(this, value)
    local source = rawget(value, "__node")
    local node = rawget(this, "__node")
    node.isMoved = true
    node:setMatrix(source.matrix)
    node:setColor(source.colorTransform)
end

-- There is no third dimension to turn or stretch in.
function setters.rotationX()
end

function setters.rotationY()
end

function setters.scaleZ()
end

-- Looks.

function getters.alpha(this)
    local color = rawget(this, "__node").colorTransform
    return color and color[4] or 1
end

function setters.alpha(this, value)
    local node = rawget(this, "__node")
    node.isMoved = true
    value = number(value)
    local color = node.colorTransform or NO_CHANGE
    if not DisplayObject.isNumber(value) or color[4] == value then
        return
    end
    node:setColor({
        color[1], color[2], color[3], value,
        color[5], color[6], color[7], color[8],
    })
end

function getters.visible(this)
    return rawget(this, "__node").visible
end

function setters.visible(this, value)
    local node = rawget(this, "__node")
    value = AVMValues.truthy(value)
    if node.visible ~= value then
        node.visible = value
        node:redrawParent()
    end
end

function getters.mask(this)
    return Script.of(rawget(this, "__node").mask)
end

-- One object masks only one other.
function setters.mask(this, value)
    local node, mask = rawget(this, "__node"), Script.node(value)
    if node.mask then
        node.mask.maskee = nil
        node.mask:redrawParent()
    end
    if mask then
        if mask.maskee then
            mask.maskee.mask = nil
            mask.maskee:redrawParent()
        end
        mask.maskee = node
        mask:redrawParent()
    end
    node.mask = mask
    node:redrawParent()
end

function getters.blendMode(this)
    return rawget(this, "__node").blend or "normal"
end

-- `value` is a name of render/blend.lua, or "normal" or "layer".
function setters.blendMode(this, value)
    local node = rawget(this, "__node")
    node.blend = value ~= NULL and value or nil
    node:redrawParent()
end

-- `__filters` has what the script wrote, and the node what is drawn of it. As in Flash, a script
-- gets new objects each time: to change a filter it has to write the list again.
function getters.filters(this)
    local list = rawget(this, "__filters")
    if not list or list == NULL then
        return AVMArray.empty()
    end
    local copy = {}
    for i = 0, list.length - 1 do
        copy[i + 1] = list[i]:clone()
    end
    return AVMArray.of(copy, list.length)
end

function setters.filters(this, value)
    local node = rawget(this, "__node")
    rawset(this, "__filters", value)
    node.filters = Filters.plain(value)
    node:redrawParent()
end

function getters.scrollRect(this)
    local rect = rawget(this, "__node").scrollRect
    if not rect then
        return NULL
    end
    return Rectangle.of(rect.x, rect.y, rect.x + rect.width, rect.y + rect.height)
end

-- Null shows all of it.
function setters.scrollRect(this, value)
    local node = rawget(this, "__node")
    node.scrollRect = Rectangle.plain(value)
    node:changed()
    node:redrawParent()
end

-- The node has it as { x0, y0, x1, y1 }: see render/scalegrid.lua.
function getters.scale9Grid(this)
    local grid = rawget(this, "__node").scale9Grid
    if not grid then
        return NULL
    end
    return Rectangle.of(grid[1], grid[2], grid[3], grid[4])
end

function setters.scale9Grid(this, value)
    local node, rect = rawget(this, "__node"), Rectangle.plain(value)
    local grid = nil
    if rect then
        grid = { rect.x, rect.y, rect.x + rect.width, rect.y + rect.height }
    end
    node.scale9Grid = grid
    node:redraw()
end

-- Only kept: nothing is drawn in another way for it.
function getters.cacheAsBitmap(this)
    return rawget(this, "__cached") or false
end

function setters.cacheAsBitmap(this, value)
    rawset(this, "__cached", value)
end

function getters.opaqueBackground()
    return NULL
end

function setters.opaqueBackground()
end

function getters.accessibilityProperties()
    return NULL
end

function setters.accessibilityProperties()
end

-- Its name, and what is around it.

-- Flash gives a name to who has none when a script asks for it.
function getters.name(this)
    local node = rawget(this, "__node")
    if not node.name then
        serial = serial + 1
        node.name = "instance" .. serial
        node.isNameless = true
    end
    return node.name
end

function setters.name(this, value)
    local node = rawget(this, "__node")
    node.name = AVMValues.text(value)
    node.isNameless = false
    if node.parent then
        node.parent.named = nil -- its list of children by name, made again when it is needed
    end
end

function getters.parent(this)
    return Script.of(rawget(this, "__node").parent)
end

function getters.root(this)
    return Script.of(rootOf(rawget(this, "__node")))
end

function getters.stage(this)
    return Script.of(rawget(this, "__node"):stage())
end

-- The LoaderInfo of the file it is in: the closest node above with one. A Loader without a file
-- belongs to none.
function getters.loaderInfo(this)
    local node = rawget(this, "__node")
    while node do
        if node.info then
            return node.info
        elseif node.kind == "loader" then
            return NULL
        end
        node = node.parent
    end
    return NULL
end

-- Boxes and points.

function getters.mouseX(this)
    local x = rawget(this, "__node"):globalToLocal(Pointer.x, Pointer.y)
    return x
end

function getters.mouseY(this)
    local _, y = rawget(this, "__node"):globalToLocal(Pointer.x, Pointer.y)
    return y
end

-- In the coordinates of `other`, or in its own.
function methods.getBounds(this, other)
    local node = rawget(this, "__node")
    return Rectangle.of(node:boundsIn(Script.node(other) or node))
end

-- In Flash this one leaves out the width of the lines.
methods.getRect = methods.getBounds

function methods.globalToLocal(this, point)
    return Point.of(rawget(this, "__node"):globalToLocal(point.x, point.y))
end

function methods.localToGlobal(this, point)
    return Point.of(rawget(this, "__node"):localToGlobal(point.x, point.y))
end

function methods.hitTestPoint(this, x, y, isExact)
    return rawget(this, "__node"):hitTestPoint(number(x), number(y), isExact)
end

-- Whether the boxes of the two touch on the stage. An empty one has no box.
function methods.hitTestObject(this, other)
    local x0, y0, x1, y1 = rawget(this, "__node"):boundsIn(nil)
    local otherX0, otherY0, otherX1, otherY1 = Script.node(other):boundsIn(nil)
    if x0 == nil or otherX0 == nil then
        return false
    end
    return x0 <= otherX1 and x1 >= otherX0 and y0 <= otherY1 and y1 >= otherY0
end

function methods.toString(this)
    return "[object " .. getmetatable(this).name .. "]"
end

-- The child a timeline placed with this name, which a script reads as a field: clip.door. For a
-- field of the class that was not written yet, null.
function placedChild(this, name)
    local node = rawget(this, "__node")
    if node and node.placed and type(name) == "string" then
        local child = node:placed(name)
        if child then
            return Script.of(child)
        end
    end
    if getmetatable(this).kinds[name] == "slot" then
        return NULL
    end
    return nil
end

-- The main timeline of the file an object is in; the stage for what a script put on it.
function rootOf(node)
    while node do
        if node.isRoot or node.kind == "stage" then
            return node
        end
        node = node.parent
    end
    return nil
end

-- Does nothing. The one of EventDispatcher would take an argument as the target of the events.
function init()
end

function newNode()
    return DisplayObject()
end

Bridge.DisplayObject = {
    allocate = Script.allocate,
    init = init,
    fallback = placedChild,
    methods = methods,
    getters = getters,
    setters = setters,
    newNode = newNode,
}

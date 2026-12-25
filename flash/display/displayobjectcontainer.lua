-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.DisplayObjectContainer: what has children. First the node, and then what a script
-- does with it. Indexes count from 0, as in Flash; `children` is a Lua list from 1.
--
-- The list is never changed: every change makes another. A script can add and remove children while
-- something walks them, and who walks keeps the list it started with.
--
-- `byDepth` has the ones a timeline placed: it only knows children by their depth. A script can
-- take one of those out, or move it, and the timeline then no longer finds it.
-- References:
-- https://github.com/ruffle-rs/ruffle/blob/master/core/src/display_object/container.rs and
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/DisplayObjectContainer.html
DisplayObjectContainer = DisplayObject:extend()

DisplayObjectContainer.kind = "container"

local rawget = rawget

local NULL = AVMValues.NULL
local int = AVMValues.int

local setChildren, listWith, listWithout, indexOf, addNamed

function DisplayObjectContainer:new(movie, id)
    DisplayObjectContainer.super.new(self, movie, id)
    self.children = {} -- back to front
    self.byDepth = {}
    self.named = nil -- name -> child that a timeline placed, nil when it has to be made again
    self.graphics = nil -- what a script drew in it, under the children
    self.mouseChildren = true
end

-- Puts `child` at `index`. Who calls it took it out of where it was.
function DisplayObjectContainer:insert(child, index)
    child.parent = self
    child:cut()
    setChildren(self, listWith(self.children, child, index))
    child:passMarks(self)
end

-- Puts a child of the timeline above those of lower depths.
function DisplayObjectContainer:insertAtDepth(child, depth)
    -- it goes right under the closest one above
    local above, aboveDepth = nil, math.huge
    for otherDepth, other in pairs(self.byDepth) do
        if otherDepth > depth and otherDepth < aboveDepth then
            above, aboveDepth = other, otherDepth
        end
    end
    child.depth = depth
    self.byDepth[depth] = child
    local index = above and indexOf(self.children, above)
    self:insert(child, index or #self.children)
end

function DisplayObjectContainer:remove(child)
    if self.byDepth[child.depth] == child then
        self.byDepth[child.depth] = nil
    end
    local index = indexOf(self.children, child)
    if index then
        setChildren(self, listWithout(self.children, index))
        child.parent = nil
    end
end

-- Moves a child that is already here to `index`.
function DisplayObjectContainer:moveTo(child, index)
    local at = indexOf(self.children, child)
    if at and at ~= index then
        setChildren(self, listWith(listWithout(self.children, at), child, index))
    end
end

-- Exchanges the children at two indexes.
function DisplayObjectContainer:swap(index, otherIndex)
    local list = {}
    for i, child in ipairs(self.children) do
        list[i] = child
    end
    list[index + 1], list[otherIndex + 1] = list[otherIndex + 1], list[index + 1]
    setChildren(self, list)
end

-- -1 when it is not a child.
function DisplayObjectContainer:indexOf(child)
    return indexOf(self.children, child) or -1
end

-- Whether `node` is this one or is under it, however deep.
function DisplayObjectContainer:holds(node)
    while node do
        if node == self then
            return true
        end
        node = node.parent
    end
    return false
end

-- The child a timeline placed with this name, which scripts reach as a property.
function DisplayObjectContainer:placed(name)
    local named = self.named
    if not named then
        named = {}
        for _, child in ipairs(self.children) do
            addNamed(named, child)
        end
        self.named = named
    end
    return named[name]
end

function DisplayObjectContainer:contentBounds()
    local x0, y0, x1, y1
    if self.graphics then
        x0, y0, x1, y1 = self.graphics:bounds()
    end
    for _, child in ipairs(self.children) do
        x0, y0, x1, y1 = Bounds.union(x0, y0, x1, y1, child:parentBounds())
    end
    return x0, y0, x1, y1
end

-- Whether the point x, y is on what it or its children draw. (The `contains` of the scripts is
-- another thing: there it is `holds`.)
function DisplayObjectContainer:contains(x, y)
    if not self:canContain(x, y) then
        return false
    end
    if self.graphics and self.graphics:contains(x, y) then
        return true
    end
    local children = self.children
    for i = #children, 1, -1 do
        local child = children[i]
        if child.visible and not child.clipDepth then
            local childX, childY = child:fromParent(x, y)
            if childX and child:contains(childX, childY) then
                return true
            end
        end
    end
    return false
end

-- Whether there can be anything at x, y: a look at its box, to not go over all that is in it.
function DisplayObjectContainer:canContain(x, y)
    return self.hasButton or DisplayObject.contains(self, x, y)
end

function setChildren(container, list)
    container.children = list
    container.named = nil
    container:changed()
end

-- The list with `child` at `index`, from 0. What is there and after it goes one up.
function listWith(list, child, index)
    local grown = {}
    index = math.max(0, math.min(index, #list))
    for i = 1, index do
        grown[i] = list[i]
    end
    grown[index + 1] = child
    for i = index + 1, #list do
        grown[i + 1] = list[i]
    end
    return grown
end

-- The list without the child at `index`, from 0.
function listWithout(list, index)
    local shorter = {}
    for i = 1, index do
        shorter[i] = list[i]
    end
    for i = index + 2, #list do
        shorter[i - 1] = list[i]
    end
    return shorter
end

-- From 0, nil when it is not there.
function indexOf(list, child)
    for i = 1, #list do
        if list[i] == child then
            return i - 1
        end
    end
    return nil
end

-- Only a name given by a file counts, and of two with the same the one under.
function addNamed(named, child)
    if child.name and child.born and not child.isNameless and not named[child.name] then
        named[child.name] = child
    end
end

-- What the scripts see.

local methods, getters, setters = {}, {}, {}

local init, addAt, removeChild, childAt, childOf, addUnderPoint, throwRange

function getters.numChildren(this)
    return #rawget(this, "__node").children
end

function getters.mouseChildren(this)
    return rawget(this, "__node").mouseChildren ~= false
end

function setters.mouseChildren(this, value)
    rawget(this, "__node").mouseChildren = AVMValues.truthy(value)
end

function getters.textSnapshot()
    return NULL
end

function methods.addChild(this, child)
    return addAt(this, child, math.huge)
end

function methods.addChildAt(this, child, index)
    if index < 0 or index > #rawget(this, "__node").children then
        throwRange()
    end
    return addAt(this, child, index)
end

function methods.removeChild(this, child)
    return removeChild(this, childOf(this, child))
end

function methods.removeChildAt(this, index)
    return removeChild(this, childAt(this, index))
end

-- From `first` to `last`, both included; all of them without arguments.
function methods.removeChildren(this, first, last)
    -- the node makes another list at each change: this one stays as it is
    local children = rawget(this, "__node").children
    first, last = first or 0, math.min(last or math.huge, #children - 1)
    for i = first, last do
        removeChild(this, children[i + 1])
    end
end

function methods.getChildAt(this, index)
    return Script.of(childAt(this, index))
end

function methods.getChildByName(this, name)
    for _, child in ipairs(rawget(this, "__node").children) do
        if child.name == name then
            return Script.of(child)
        end
    end
    return NULL
end

function methods.getChildIndex(this, child)
    local node = childOf(this, child)
    return rawget(this, "__node"):indexOf(node)
end

function methods.setChildIndex(this, child, index)
    local node = rawget(this, "__node")
    local childNode = childOf(this, child)
    if index < 0 or index >= #node.children then
        throwRange()
    end
    node:moveTo(childNode, index)
end

function methods.swapChildren(this, first, second)
    local node = rawget(this, "__node")
    node:swap(node:indexOf(childOf(this, first)), node:indexOf(childOf(this, second)))
end

function methods.swapChildrenAt(this, first, second)
    rawget(this, "__node"):swap(first, second)
end

-- Whether `other` is the object itself or anywhere under it.
function methods.contains(this, other)
    return rawget(this, "__node"):holds(Script.node(other))
end

-- `point` is of the stage.
function methods.getObjectsUnderPoint(this, point)
    local list = {}
    addUnderPoint(list, rawget(this, "__node"), point)
    return AVMArray.of(list, #list)
end

function methods.areInaccessibleObjectsUnderPoint()
    return false
end

-- `child` moves in, from wherever it was.
function addAt(this, child, index)
    local node, parent = Script.node(child), rawget(this, "__node")
    if not node then
        AVMRuntime.throw("TypeError", 2007, "Parameter child must be non-null.")
    end
    if node.children and node:holds(parent) then
        AVMRuntime.throw("ArgumentError", 2150, "An object cannot be added as a child to one of "
            .. "it's children (or children's children, etc.).")
    end
    if node.parent == parent then
        parent:moveTo(node, math.min(index, #parent.children - 1))
        return child
    end

    -- out of where it was
    if node.parent then
        Script.onRemoved(node)
        -- what listened can have taken it out itself
        if node.parent then
            Script.keepField(node.parent, node)
            node.parent:remove(node)
        end
    end

    -- and into its new place
    Player.unadopt(node)
    node:leaveTimeline()
    parent:insert(node, index)
    Script.onAdded(node)
    return child
end

-- Takes out the node `child`, and answers its object.
function removeChild(this, child)
    Script.onRemoved(child)
    -- what listened can have taken it out itself
    local parent = rawget(this, "__node")
    if child.parent == parent then
        Script.keepField(parent, child)
        parent:remove(child)
        Player.release(child)
    end
    return Script.of(child)
end

-- The node at `index`.
function childAt(this, index)
    local child = rawget(this, "__node").children[int(index) + 1]
    if not child then
        throwRange()
    end
    return child
end

-- The node of `child`, which has to be a child of `this`.
function childOf(this, child)
    local node = Script.node(child)
    if not node or node.parent ~= rawget(this, "__node") then
        AVMRuntime.throw("ArgumentError", 2025,
            "The supplied DisplayObject must be a child of the caller.")
    end
    return node
end

-- Adds to `list` the objects under `node` that draw something at `point`, from back to front.
function addUnderPoint(list, node, point)
    for _, child in ipairs(node.children or {}) do
        if child.visible and child.children then
            addUnderPoint(list, child, point)
        elseif child.visible and child:hitTestPoint(point.x, point.y, true) then
            list[#list + 1] = Script.of(child)
        end
    end
end

function throwRange()
    AVMRuntime.throw("RangeError", 2006, "The supplied index is out of bounds.")
end

-- Makes the children of the first frame now, so that the constructor of a class finds them.
function init(this)
    local children = rawget(this, "__node").children
    for i = 1, #children do
        Player.construct(children[i])
    end
end

Bridge.DisplayObjectContainer = {
    slots = { tabChildren = { "Boolean", true } },
    init = init,
    methods = methods,
    getters = getters,
    setters = setters,
}

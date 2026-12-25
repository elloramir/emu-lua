-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Walks the tree of a node from back to front and fills a Batch: an instance and the triangles of
-- each shape, and the commands that draw them. Only Batch uses it.
--
-- What changes again and again does not have all around it made again: a branch that does gets a
-- Batch of its own (its `isBatch`), and the one above only says where it goes.
--
-- The triangles are split in blocks. A block should start at the same object every time, or a shape
-- that changes size would shift all that follows from one block to the next.
--
-- An object with a hard glow (see render/filterpass.lua) is drawn first in the color of the glow,
-- moved to eight sides, and then as it is: its outline. The tree is walked for the first side, and
-- the others are the same shapes moved (render/fragment.lua).
--
-- It runs for every body that moves, on every tick, so it makes no garbage: the walk is a loop with
-- its own stack, kept between compiles, and not functions that call themselves.
-- Reference for the masks of a timeline: chapter 3, "Clipping layers", of
-- https://open-flash.github.io/mirrors/swf-spec-19.pdf
BatchCompiler = {}

-- Vertices of a block. A block is cut at BLOCK_VERTICES. When the next block already has a start
-- from the last compile, this one can grow to BLOCK_LIMIT, waiting for that object to come.
local BLOCK_VERTICES = 32768
local BLOCK_LIMIT    = 49152

-- When a branch that keeps changing gets a batch of its own: after changing in so many compiles,
-- with so many shapes; any number of them in a batch that is big itself.
local HOT_COMPILES = 3
local OWN_INSTANCES = 40
local BIG_BATCH = 300

-- A branch is kept in a Fragment after it was the same in so many compiles.
local KEPT_HITS = 2

local MATRIX_BYTES = MatrixStack.DOUBLES * ffi.sizeof("double") -- of a level

-- the sides an outline is made of
local RIM_SIDES = {}
for i = 0, 7 do
    local angle = i / 8 * math.pi * 2
    RIM_SIDES[i + 1] = { x = math.cos(angle), y = math.sin(angle) }
end

-- The stack. Each level is a list of children being drawn, with what they get from above. Their
-- matrices are in the MatrixStack: level n has those of the node whose children they are, and level
-- n + 1 those of the child being drawn.
local top = 0
local childrenAt = {} -- level -> its list of children
local nextAt = {} -- level -> index of the next child to draw
local colorAt = {} -- level -> color matrix of what is above, nil for none
local blendAt = {} -- level -> blend of what is above, nil for none
local ownerAt = {} -- level -> the node whose children they are
local startAt = {} -- level -> how many instances there were before it
local oddAt = {} -- level -> what `oddCount` was before it

-- The compile that is running: there is only one at a time.
local batch, geometryCache
local root -- the node of the batch
local isWhole -- everything goes in this batch, for a picture that is made once
local instanceCount, missingCount
local block -- the one being filled
local command -- the one that takes the next triangles, nil to start another
local maskLevel -- masks around what is being drawn
local isMasking -- drawing a mask, not a picture
local isRim = false -- drawing an outline

local recorder = nil -- the Fragment that takes note of the shapes, nil for none
local isKeeping = false -- the shapes go to it and not to the batch
local oddCount -- how many things were found that a fragment can not have
local sides = Fragment() -- the first side of an outline
local placed = ffi.new("double[?]", MatrixStack.DOUBLES) -- the matrices of a shape of a fragment
local outerMatrices = ffi.new("double[?]", MatrixStack.DOUBLES)

local walk, finishLevel, visit, visitClipped, visitMasked, colorOf, ownColor, rimOf, drawRim
local drawSide, repeatSide, drawKept, keep, addKept
local drawObject, wantsBatch, canKeep, pushChildren
local beginMask, closeMask, endMask, drawMaskNode
local addPlaced, addPicture, geometryOf, addGeometry, addShape, addInstance, blockFor, openDraw
local countChanges

-- Fills `target`, which has to be empty, with what is in `node`: not its own matrix, colors or
-- mask, which are of whoever draws it. Returns how many shapes were left out because `geometry`
-- (the GeometryCache) does not have them yet. With `isAll` no branch gets a batch of its own.
function BatchCompiler.compile(target, node, geometry, isAll)
    batch = target
    geometryCache = geometry
    root = node
    isWhole = isAll or false
    instanceCount = 0
    missingCount = 0
    block = batch:nextBlock(0)
    command = nil
    maskLevel = 0
    isMasking = false
    isRim = false
    recorder, isKeeping = nil, false
    oddCount = 0

    top = 0
    MatrixStack.setIdentity(1)
    drawObject(node, 0, nil, nil)
    walk(0)
    if not isWhole and node.children then
        countChanges(node.children)
    end

    -- do not keep what is not in use alive
    batch = nil
    geometryCache = nil
    root = nil
    block = nil
    command = nil
    return missingCount
end

-- Draws what is on the stack above the level `base`.
function walk(base)
    while top > base do
        local level = top
        local index = nextAt[level]
        local child = childrenAt[level][index]
        if not child then
            finishLevel(level)
        elseif child.clipDepth and not isMasking then
            nextAt[level] = visitClipped(level, index) + 1
        else
            nextAt[level] = index + 1
            visit(child, level, blendAt[level])
        end
    end
end

-- All the children of a level are drawn: back to the one below.
function finishLevel(level)
    local owner = ownerAt[level]
    if not isKeeping then
        owner.instanceCount = instanceCount - startAt[level]
    end
    -- a mask takes only the shapes of what is in it, so it does not tell
    if not isKeeping and not isMasking then
        owner.plainRevision = oddCount == oddAt[level] and owner.revision or nil
    end
    childrenAt[level] = nil
    ownerAt[level] = nil
    colorAt[level] = nil
    blendAt[level] = nil
    top = level - 1
end

-- Draws a node with its mask and its outline. `level` is the top of the stack and the one `child`
-- is in.
function visit(child, level, blend)
    if not child.visible or (child.maskee and not isMasking) then
        return
    end

    MatrixStack.setChild(level, child)
    local color = colorOf(child, colorAt[level])

    -- a blend goes down to the shapes: "layer" would need a picture of the whole object
    local own = child.blend
    if own and own ~= "normal" and own ~= "layer" then
        blend = own
    end

    if isMasking then
        drawObject(child, level, color, blend)
        return
    end
    if child.mask or child.scrollRect then
        visitMasked(child, level, color, blend)
        return
    end

    local rim = rimOf(child)
    if rim then
        drawRim(child, level, rim, blend)
        MatrixStack.setChild(level, child) -- the outline moved them
    end
    drawObject(child, level, color, blend)
end

-- Draws a node inside its `mask` and its `scrollRect`: the masks, the node, and the masks again to
-- take them away.
function visitMasked(child, level, color, blend)
    local mask, rect = child.mask, child.scrollRect
    local maskPush, rectPush = nil, nil
    if mask then
        maskPush = beginMask()
        drawMaskNode(mask, level)
        closeMask()
        MatrixStack.setChild(level, child) -- the mask was drawn over them
    end
    if rect then
        rectPush = beginMask()
        local shown = geometryCache:rectangle(0, 0, rect.width, rect.height)
        addGeometry(root, shown, level + 1, nil, nil)
        closeMask()
        MatrixStack.moveInside(level + 1, -rect.x, -rect.y)
    end

    -- an empty mask hides everything
    if (not maskPush or maskPush.count > 0) and (not rectPush or rectPush.count > 0) then
        drawObject(child, level, color, blend)
        walk(level)
    end
    if rectPush then
        endMask(rectPush)
    end
    if maskPush then
        endMask(maskPush)
    end
end

-- A child with a `clipDepth` is not seen: it masks the ones after it up to that depth. Draws it as
-- a mask and then those children inside it. Returns the index of the last one.
function visitClipped(level, index)
    local children = childrenAt[level]
    local mask = children[index]
    local last = index
    while children[last + 1] and children[last + 1].depth <= mask.clipDepth do
        last = last + 1
    end
    if last == index or not mask.visible then
        return last
    end

    local push = beginMask()
    visit(mask, level, nil)
    walk(level)
    closeMask()

    -- an empty mask hides everything
    if push.count > 0 then
        for i = index + 1, last do
            visit(children[i], level, blendAt[level])
            walk(level)
        end
    end
    endMask(push)
    return last
end

-- The color matrix of `child` under `parent`, the one of what is above it (see math/color.lua).
-- The last result is kept on the child: colors seldom change, and a table that stays the same lets
-- its own children keep theirs.
function colorOf(child, parent)
    -- an outline has colors of its own, and the object is drawn again right after it
    local field = isRim and "rimColorKept" or "colorKept"
    local kept = child[field]
    if not kept then
        kept = {}
        child[field] = kept
    elseif kept.colorTransform == child.colorTransform
        and kept.filters == child.filters and kept.parent == parent then
        return kept.result
    end

    kept.colorTransform = child.colorTransform
    kept.filters = child.filters
    kept.parent = parent
    kept.result = Color.compose(ownColor(child), parent)
    return kept.result
end

-- What an object does to the colors of what it shows: its filters, then its color transform.
function ownColor(child)
    local matrix = nil
    for _, filter in ipairs(child.filters or {}) do
        if filter.matrix then
            matrix = Color.compose(matrix, Color.ofFilter(filter.matrix))
        end
    end
    if child.colorTransform then
        matrix = Color.compose(matrix, Color.ofTransform(child.colorTransform))
    end
    return matrix
end

-- The outline `child` asks for, nil for none. In a picture of the object (see FilterCache) the
-- outline is one more of its filters.
function rimOf(child)
    local filters = child.filters
    if not filters or FilterCache.wants(child) then
        return nil
    end
    for i = 1, #filters do
        if filters[i].rim then
            return filters[i].rim
        end
    end
    return nil
end

-- The copies of `child` that make its outline. Each is drawn whole before the next.
function drawRim(child, level, rim, blend)
    -- kept on the filter, as colorOf does, to make no garbage
    local parent = colorAt[level]
    if rim.result == nil or rim.parent ~= parent then
        rim.parent, rim.result = parent, Color.compose(rim.color, parent)
    end

    -- its radius is in the coordinates of the batch, and those of a fragment are not
    oddCount = oddCount + 1

    -- an outline inside another is only walked: it is recorded as part of that one
    local wasRim = isRim
    isRim = true
    local isRecorder = recorder == nil
    local oddBefore = oddCount
    if isRecorder then
        sides:clear()
        recorder = sides
    end
    drawSide(child, level, rim, blend, RIM_SIDES[1])
    if isRecorder then
        recorder = nil
    end
    local canRepeat = isRecorder and oddCount == oddBefore

    for i = 2, #RIM_SIDES do
        local side = RIM_SIDES[i]
        if canRepeat then
            repeatSide(sides, (side.x - RIM_SIDES[1].x) * rim.radius,
                (side.y - RIM_SIDES[1].y) * rim.radius)
        else
            drawSide(child, level, rim, blend, side)
        end
    end
    isRim = wasRim
end

function drawSide(child, level, rim, blend, side)
    MatrixStack.setChild(level, child)
    MatrixStack.move(level + 1, side.x * rim.radius, side.y * rim.radius)
    drawObject(child, level, rim.result, blend)
    walk(level)
end

-- Adds the shapes of an outline again, x, y farther each time.
function repeatSide(fragment, x, y)
    local m = fragment.matrices
    for i = 1, fragment.count do
        local q = (i - 1) * MatrixStack.DOUBLES
        ffi.copy(placed, m + q, MATRIX_BYTES)
        placed[4], placed[5] = placed[4] + x, placed[5] + y
        placed[10], placed[11] = placed[10] + x, placed[11] + y
        addInstance(fragment.shapes[i], fragment.geometries[i], placed, 0,
            fragment.colors[i] or nil, fragment.blends[i] or nil)
    end
end

-- Draws what is in `child` from the fragment of an earlier compile, when nothing in it changed:
-- most of a body that moves are parts that stand still inside. Answers false when it has to be
-- walked. A fragment is only made for what stood still a few times, and has nothing but shapes.
function drawKept(child, level, color)
    local field = isRim and "rimKept" or "kept"
    local kept = child[field]
    if not kept then
        kept = { hits = 0 }
        child[field] = kept
    end
    if kept.revision ~= child.revision or kept.color ~= color then
        kept.revision, kept.color, kept.hits = child.revision, color, 0
        kept.fragment = nil
        return false
    end

    if not kept.fragment then
        kept.hits = kept.hits + 1
        if kept.hits < KEPT_HITS or isKeeping then
            return false
        end
        kept.fragment = keep(child, level, color)
    end
    addKept(kept.fragment, level + 1)
    child.instanceCount = kept.fragment.count
    return true
end

-- The fragment of what is in `child`, in its own coordinates. The batch gets nothing.
function keep(child, level, color)
    local outerRecord = recorder
    local fragment = Fragment()
    recorder, isKeeping = fragment, true
    ffi.copy(outerMatrices, MatrixStack.values + (level + 1) * MatrixStack.DOUBLES, MATRIX_BYTES)
    MatrixStack.setIdentity(level + 1)
    drawObject(child, level, color, nil)
    walk(level)
    ffi.copy(MatrixStack.values + (level + 1) * MatrixStack.DOUBLES, outerMatrices, MATRIX_BYTES)
    recorder, isKeeping = outerRecord, false
    return fragment
end

-- Adds the shapes of a fragment, whose coordinates are those of `level`.
function addKept(fragment, level)
    for i = 1, fragment.count do
        MatrixStack.multiply(level, fragment.matrices, (i - 1) * MatrixStack.DOUBLES, placed)
        addShape(fragment.shapes[i], fragment.geometries[i], placed, 0,
            fragment.colors[i] or nil, fragment.blends[i] or nil)
    end
end

-- Adds what a node draws, and puts its children on the stack. Its matrices are in level + 1.
function drawObject(child, level, color, blend)
    if child.kind == "bitmap" then
        addPicture(child, level + 1, color)
        return
    end
    -- the filters of the root are not here: whoever draws the batch applies them
    if child ~= root and not isMasking and FilterCache.wants(child) then
        if not isWhole then
            child.isBatch = true
        end
        addPlaced("filtered", child, level + 1, color).blend = blend
        return
    end
    if wantsBatch(child, blend) then
        child.isBatch = true
        addPlaced("batch", child, level + 1, color)
        return
    end
    if not isWhole then
        child.isBatch = child == root
    end
    if child.children and canKeep(child, blend) and drawKept(child, level, color) then
        return
    end

    local geometry = geometryOf(child)
    if geometry then
        addGeometry(child, geometry, level + 1, color, blend)
    end
    if child.children then
        pushChildren(child, level + 1, color, blend)
    end
end

-- Whether `child` is drawn from a batch of its own. Not in a mask, whose triangles go in one
-- command, nor under a blend, that is of each shape.
function wantsBatch(child, blend)
    return child.isHot and not isMasking and not isWhole and not isKeeping and child ~= root
        and blend == nil and child.children ~= nil
end

-- Whether what was in `child` the last time could be in a fragment, and is there still.
function canKeep(child, blend)
    return child.plainRevision == child.revision and blend == nil and child ~= root
        and not isMasking and not isWhole
end

-- Puts the children of a node on the stack, as `level`. The matrices of the node are already there.
function pushChildren(node, level, color, blend)
    top = level
    childrenAt[level] = node.children
    ownerAt[level] = node
    startAt[level] = instanceCount
    oddAt[level] = oddCount
    nextAt[level] = 1
    colorAt[level] = color
    blendAt[level] = blend
end

-- Starts a mask: the shapes that are drawn until closeMask, however deep, go in the one command it
-- answers. What is drawn from there until endMask is only seen inside them.
function beginMask()
    oddCount = oddCount + 1
    maskLevel = maskLevel + 1
    isMasking = true
    command = batch:addCommand("push", block, block.indexCount, 0, maskLevel, nil)
    return command
end

function closeMask()
    isMasking = false
    command = nil
end

-- Takes away the mask of the command `push`, by drawing it again.
function endMask(push)
    if push.count > 0 then
        batch:addCommand("pop", push.block, push.first, push.count, maskLevel, nil)
    end
    command = nil
    maskLevel = maskLevel - 1
end

-- Draws the `mask` of a node, which can be anywhere in the tree. It masks even when it is not
-- visible, so its `visible` is not looked at.
function drawMaskNode(mask, level)
    MatrixStack.setNode(level + 1, mask, root)
    drawObject(mask, level, nil, nil)
    walk(level)
end

-- Adds a command that draws something that is not triangles of this batch. Returns it.
function addPlaced(op, node, level, color)
    oddCount = oddCount + 1
    local placed = batch:addCommand(op, nil, 0, 1, maskLevel, nil)
    placed.node = node
    placed.color = color
    placed.place = placed.place or {} -- the command, and its table, can be of an older compile
    MatrixStack.copyTo(level, placed.place)
    command = nil
    return placed
end

-- A bitmap is not in the atlas: it is drawn by itself, from its own texture. As a mask it is its
-- box.
function addPicture(child, level, color)
    if not isMasking then
        addPlaced("picture", child, level, color)
        return
    end
    local x0, y0, x1, y1 = child:bounds()
    if x0 then
        addGeometry(child, geometryCache:rectangle(x0, y0, x1, y1), level, nil, nil)
    end
end

-- What a node draws by itself: false or nil for nothing.
function geometryOf(node)
    if node.kind == "text" then
        return node:geometry(geometryCache)
    end
    if node.kind ~= "shape" then
        local graphics = node.graphics
        return graphics and not graphics:isEmpty() and graphics:geometry(geometryCache)
    end

    -- nil is not made yet, false draws nothing
    local geometry = geometryCache:get(node.file, node.id)
    if geometry == nil then
        missingCount = missingCount + 1
        oddCount = oddCount + 1
    elseif geometry and node.parent and node.parent.scale9Grid then
        oddCount = oddCount + 1 -- it changes with the size of its parent
        return ScaleGrid.geometry(node, geometry)
    end
    return geometry
end

-- Adds the triangles of `shape`, whose matrices are in `level`.
function addGeometry(shape, geometry, level, color, blend)
    addShape(shape, geometry, MatrixStack.values, level * MatrixStack.DOUBLES, color, blend)

    -- a blend that reads what is under needs a copy of it as big as the shape
    if not isMasking and not isKeeping and command.passes[1].needsBackdrop then
        oddCount = oddCount + 1
        local x0, y0, x1, y1 = shape:bounds()
        if x0 then
            MatrixStack.widen(command.box, level, x0, y0, x1, y1)
        end
    end
end

-- The same, but for the box of the command. The matrices are in the C array `m`, from `q` on.
function addShape(shape, geometry, m, q, color, blend)
    if recorder then
        recorder:add(shape, geometry, m, q, color, blend)
    end
    if not isKeeping then
        addInstance(shape, geometry, m, q, color, blend)
    end
end

function addInstance(shape, geometry, m, q, color, blend)
    -- a mask stays in one block: its "push" and "pop" draw one range
    if not isMasking then
        block = blockFor(shape, geometry.count)
        openDraw(Blend.passesOf(blend))
    end

    -- its instance, and its triangles in the command
    local instance = instanceCount
    instanceCount = instance + 1
    local added = blend == "add" and 1 or 0
    batch.instances:reserve(instanceCount)
    batch.instances:writeAt(instance, m, q, color, added)
    block:add(geometry)
    command.count = command.count + geometry.indexCount
end

-- The block for the `count` vertices of `shape`: the one being filled, or the next.
function blockFor(shape, count)
    local used = block.vertexCount
    if used == 0 then
        block.head = shape
        return block
    end

    -- the next one starts here as it did before, or this one is full
    local following = batch.blocks[batch.blockCount + 1]
    local isItsStart = following and following.head == shape
    local limit = BLOCK_LIMIT
    if not (following and following.head) then
        limit = BLOCK_VERTICES
    end
    if not isItsStart and used + count <= limit then
        return block
    end

    block = batch:nextBlock(instanceCount)
    block.head = shape
    return block
end

-- Makes `command` one that draws with `passes` inside the current masks: the last one if it does.
function openDraw(passes)
    if command and command.op == "draw"
        and command.block == block
        and command.passes == passes and command.level == maskLevel then
        return
    end
    command = batch:addCommand("draw", block, block.indexCount, 0, maskLevel, passes)
    if passes[1].needsBackdrop then
        local box = command.box or {}
        command.box = box
        box[1], box[2], box[3], box[4] = math.huge, math.huge, -math.huge, -math.huge
    end
end

-- Counts in how many compiles each branch was found changed, and marks the ones that need a batch.
-- What did not change has nothing under it to look at.
function countChanges(children)
    for i = 1, #children do
        local child = children[i]
        if child.children and child.compiledRevision ~= child.revision and not child.isBatch then
            child.compiledRevision = child.revision
            child.heat = (child.heat or 0) + 1
            local isBig = (child.instanceCount or 0) >= OWN_INSTANCES or instanceCount >= BIG_BATCH
            if child.heat > HOT_COMPILES and isBig then
                child.isHot = true
            end
            countChanges(child.children)
        end
    end
end

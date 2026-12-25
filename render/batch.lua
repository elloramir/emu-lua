-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A branch of the display list ready to draw: its triangles, its instances (matrices and colors)
-- and the list of commands the Renderer runs. All of it is made again (by BatchCompiler) when the
-- tree of the node changes; between two ticks of the movie the shader moves the instances and
-- nothing is made.
--
-- The triangles are in blocks (Mesh), so that a change uploads only the block it is in.
--
-- A command draws the triangles of `count` indices of its `block` from `first` on (from 0). By its
-- `op`:
--   draw   with the `passes` of its blend (render/blend.lua), where the stencil is `level`: inside
--          that many masks. A blend that reads what is under it has a `box` { x0, y0, x1, y1 }
--          around its triangles
--   push   adds the triangles to the stencil, as the mask of `level`
--   pop    takes the same mask away
-- or draws something else, that has no block, with the matrices of `place` (of the tick before,
-- then of now) and the color matrix `color`:
--   batch    the batch of `node`
--   picture  the bitmap of `node`
--   filtered the picture of `node` with its filters, over what is there with its `blend`
Batch = Object:extend()

-- of all the batches: one made again for a node never has the version the one before had
local lastVersion = 0

function Batch:new()
    self.blocks = {} -- the first `blockCount` are in use, the rest are kept for later
    self.blockCount = 0
    self.instances = InstanceBuffer()
    self.commands = {}
    self.spareCommands = {} -- tables of old commands, to use again
    self.version = 0 -- a new one each time it is compiled

    -- what it was compiled from
    self.isCompiled = false
    self.revision = nil
    self.geometryVersion = nil
    self.missing = 0 -- shapes left out because their geometry was not made yet
end

-- Compiles `node` again if it, or a shape in `geometry` that it waits for, changed. See
-- BatchCompiler.compile for `isWhole`.
function Batch:update(node, geometry, isWhole)
    if self:isUpToDate(node, geometry) then
        return
    end

    self.revision = node.revision
    self.geometryVersion = geometry.version
    self:clear()
    self.missing = BatchCompiler.compile(self, node, geometry, isWhole)
    self.instances:upload()
    for i = 1, self.blockCount do
        self.blocks[i]:upload()
    end
    -- a block out of use must not make the next compile split where it started
    for i = self.blockCount + 1, #self.blocks do
        self.blocks[i].head = nil
    end
    self.isCompiled = true
    lastVersion = lastVersion + 1
    self.version = lastVersion
end

function Batch:isUpToDate(node, geometry)
    local isSameGeometry = self.missing == 0 or self.geometryVersion == geometry.version
    return self.isCompiled and self.revision == node.revision and isSameGeometry
end

-- Puts the next block in use and returns it. It starts at the instance `firstInstance`.
function Batch:nextBlock(firstInstance)
    self.blockCount = self.blockCount + 1
    local block = self.blocks[self.blockCount]
    if not block then
        block = Mesh()
        self.blocks[self.blockCount] = block
    end
    block:reset()
    block.firstInstance = firstInstance
    return block
end

function Batch:clear()
    self.blockCount = 0
    local commands, spare = self.commands, self.spareCommands
    for i = #commands, 1, -1 do
        spare[#spare + 1] = commands[i]
        commands[i] = nil
    end
end

-- Adds a command to the end of the list and returns it. `passes` is for "draw" only.
function Batch:addCommand(op, block, first, count, level, passes)
    local spare = self.spareCommands
    local command = spare[#spare]
    if command then
        spare[#spare] = nil
    else
        command = {}
    end

    command.op = op
    command.block = block
    command.first = first
    command.count = count
    command.level = level
    command.passes = passes
    command.node = nil
    self.commands[#self.commands + 1] = command
    return command
end

function Batch:release()
    for _, block in ipairs(self.blocks) do
        block:release()
    end
    self.blocks = {}
    self.blockCount = 0
    self.instances:release()
    self.commands = {}
    self.spareCommands = {}
    self.isCompiled = false
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A list of the shapes that BatchCompiler found in a branch of the tree, with their matrices, to be
-- added again without a walk: the sides of an outline, and what is in a branch that did not change.
Fragment = Object:extend()

local DOUBLES = MatrixStack.DOUBLES
local LEVEL_BYTES = DOUBLES * ffi.sizeof("double")

local MIN_CAPACITY = 4

function Fragment:new()
    self.count = 0
    self.capacity = 0
    self.matrices = nil -- C array, as the levels of MatrixStack
    self.shapes = {}
    self.geometries = {}
    self.colors = {} -- color matrix, false for none
    self.blends = {} -- the same
end

function Fragment:clear()
    for i = 1, self.count do
        self.shapes[i], self.geometries[i] = nil, nil
        self.colors[i], self.blends[i] = nil, nil
    end
    self.count = 0
end

-- The matrices are in the C array `m`, from `q` on.
function Fragment:add(shape, geometry, m, q, color, blend)
    if self.count == self.capacity then
        local capacity = math.max(MIN_CAPACITY, self.capacity * 2)
        local grown = ffi.new("double[?]", capacity * DOUBLES)
        if self.matrices then
            ffi.copy(grown, self.matrices, self.capacity * LEVEL_BYTES)
        end
        self.matrices, self.capacity = grown, capacity
    end
    ffi.copy(self.matrices + self.count * DOUBLES, m + q, LEVEL_BYTES)

    local index = self.count + 1
    self.count = index
    self.shapes[index] = shape
    self.geometries[index] = geometry
    self.colors[index] = color or false
    self.blends[index] = blend or false
end

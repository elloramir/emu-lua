-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Memory out of Lua, that threads can hand to each other without a copy (see platform/channel.lua).
-- A Block is a struct of C, with
--   bytes   a uint8_t *, that is good while the Block is
--   size    how many there are
-- It is let go of with `release`, or when nobody has it any more. Its garbage weighs nothing for
-- the collector: who makes many big ones releases them.
Block = {}

local methods = {}

-- Of `size` bytes, all 0.
function Block.new(size)
    return Block.take(Native.emu_block_new(size))
end

-- With the bytes of a text.
function Block.of(text)
    local block = Block.new(#text)
    ffi.copy(block.bytes, text, #text)
    return block
end

-- Makes a Block of what a function of native/ answered, or raises its error when it failed.
function Block.take(block)
    if block == nil then
        error(ffi.string(Native.emu_error()), 3)
    end
    return ffi.gc(block, Native.emu_block_free)
end

function Block.isBlock(value)
    return type(value) == "cdata" and ffi.istype("emu_block *", value)
end

function methods:release()
    ffi.gc(self, nil)
    Native.emu_block_free(self)
end

function methods:text()
    return ffi.string(self.bytes, self.size)
end

ffi.metatype("emu_block", { __index = methods })

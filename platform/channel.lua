-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A line of messages between threads: the first that goes in is the first that comes out. A
-- message is a text, or a table of what can be written (texts, numbers, booleans and tables of
-- them). A Block that is a field of the table goes as it is, without a copy.
-- Reference: https://luajit.org/ext_buffer.html#serialize
local buffer = require("string.buffer")

Channel = Object:extend()

local BLOCKS = "__blocks" -- the field with the addresses of the ones that go

local scratch = buffer.new()

local packBlocks, unpackMessage

-- `handle` is the pointer to a channel that another thread made (see Worker), nil to make one. A
-- channel is never let go of: a thread can still be waiting for it.
function Channel:new(handle)
    self.handle = handle and ffi.cast("emu_channel *", handle) or Native.emu_channel_new()
end

function Channel:push(message)
    if type(message) == "table" then
        packBlocks(message)
    end
    local bytes, size = scratch:reset():encode(message):ref()
    Native.emu_channel_push(self.handle, bytes, size)
end

-- The next message, nil when there is none.
function Channel:pop()
    local block = Native.emu_channel_pop(self.handle)
    if block == nil then
        return nil
    end
    return unpackMessage(block)
end

-- The next message, however long it takes to come.
function Channel:wait()
    return unpackMessage(Native.emu_channel_wait(self.handle))
end

function Channel:clear()
    Native.emu_channel_clear(self.handle)
end

-- Takes the Blocks out of a message and leaves their addresses, so who sends it can not use it any
-- more. Each one gets one more owner: the Block that comes out on the other side.
function packBlocks(message)
    local blocks
    for key, value in pairs(message) do
        if Block.isBlock(value) then
            blocks = blocks or {}
            blocks[key] = tonumber(ffi.cast("intptr_t", value))
            Native.emu_block_keep(value)
            message[key] = nil -- pairs allows it, but not to add a field
        end
    end
    if blocks then
        message[BLOCKS] = blocks
    end
end

function unpackMessage(block)
    local message = scratch:reset():set(block.bytes, block.size):decode()
    scratch:reset() -- it was reading the memory of the block
    Native.emu_block_free(block)
    if type(message) ~= "table" or not message[BLOCKS] then
        return message
    end
    for key, address in pairs(message[BLOCKS]) do
        message[key] = Block.take(ffi.cast("emu_block *", ffi.cast("intptr_t", address)))
    end
    message[BLOCKS] = nil
    return message
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A thread, with a Lua state of its own: nothing is shared but what goes by the channels.
Worker = Object:extend()

-- Runs the file `path` of data/, which gets as `...` the text and the two channels: it makes
-- a Channel of each.
function Worker:new(path, text, first, second)
    self.handle = ffi.C.emulua_thread_start(path, text, first.handle, second.handle)
end

-- The text of the error that ended it, nil when there was none.
function Worker:error()
    local problem = ffi.C.emulua_thread_error(self.handle)
    return problem ~= nil and ffi.string(problem) or nil
end

-- Until it ends.
function Worker:wait()
    ffi.C.emulua_thread_wait(self.handle)
end

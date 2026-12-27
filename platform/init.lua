-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The machine, for the rest of the program: window, drawing, sound, files, threads and network. It
-- is all over native/, whose functions are hardly called from anywhere else.
-- The threads load the ones they need by themselves, in jobs/worker.lua and jobs/tasks/.

require("platform.native")
require("platform.utf8")

-- memory, time and files
require("platform.system")
require("platform.block")
require("platform.bytes")
require("platform.files")
require("platform.pixels")

-- threads
require("platform.channel")
require("platform.worker")

-- what it is drawn with
require("platform.texture")
require("platform.meshbuffer")
require("platform.program")
require("platform.typeface")
require("platform.draw")

-- the rest
require("platform.window")
require("platform.audio")
require("platform.tcp")

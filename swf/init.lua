-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The SWF format: from the bytes of a file to its shapes, fonts, images, timelines and bytecode.
-- Only what is in the file comes out of here: how it is drawn is for render/.

require("swf.inflate")
require("swf.reader")
require("swf.abcreader")
require("swf.abcpool")
require("swf.abc")
require("swf.filters")
require("swf.ops")
require("swf.button")
require("swf.shaperecords")
require("swf.shapestyles")
require("swf.shapebuilder")
require("swf.shape")
require("swf.font")
require("swf.text")
require("swf.edittext")
require("swf.morph")
require("swf.bitmap")
require("swf.sound")
require("swf.timeline")
require("swf.tags")
require("swf.file")

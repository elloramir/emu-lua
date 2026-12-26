-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- From the display list to the screen.

-- what the GPU reads
require("render.vertex")
require("render.floatimage")
require("render.painttable")
require("render.blend")
require("render.shader")
require("render.paintatlas")
require("render.instancebuffer")
require("render.mesh")

-- from the nodes to commands, and from those to the screen
require("render.geometrybuilder")
require("render.geometry")
require("render.geometrycache")
require("render.scalegrid")
require("render.filterpass")
require("render.framebuffer")
require("render.backdrop")
require("render.filtercache")
require("render.matrixstack")
require("render.fragment")
require("render.batchcompiler")
require("render.batch")
require("render.renderer")

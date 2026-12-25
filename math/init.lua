-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Plain calculations over numbers, that know nothing of Flash, files or windows. It is loaded as
-- "math.init": "math" alone is the library of Lua.

-- boxes, matrices and colors
require("math.bounds")
require("math.affine")
require("math.color")
require("math.shelfpacker")

-- from a shape to its triangles
require("math.earcut")
require("math.rings")
require("math.tessellator")
require("math.triangles")

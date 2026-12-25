-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.geom.Vector3D: only its numbers.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/geom/Vector3D.html

local init

function init(this, x, y, z, w)
    this.x, this.y, this.z, this.w = x or 0, y or 0, z or 0, w or 0
end

Bridge.Vector3D = {
    slots = {
        x = { "Number", 0 }, y = { "Number", 0 }, z = { "Number", 0 }, w = { "Number", 0 },
    },
    init = init,
}

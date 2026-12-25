-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.system.SecurityDomain: the site a movie is of. There is only one for all of them, see
-- flash/system/security.lua.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/system/SecurityDomain.html
local system = AVMNatives.package("flash.system")

local current = nil -- the only object there is

local staticGetters = {}

function staticGetters.currentDomain()
    current = current or AVMClass.construct(system.SecurityDomain)
    return current
end

Bridge.SecurityDomain = { staticGetters = staticGetters }

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.system.Security. This player keeps no site away from another: what scripts ask to be
-- allowed is allowed already. What a movie of the net can not do is read the files of the computer,
-- and that is in player/net/http.lua.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/system/Security.html
local statics = {
    REMOTE = "remote", LOCAL_WITH_FILE = "localWithFile", LOCAL_TRUSTED = "localTrusted",
    LOCAL_WITH_NETWORK = "localWithNetwork", APPLICATION = "application",
    sandboxType = "remote", exactSettings = true,
}

function statics.allowDomain()
end

function statics.allowInsecureDomain()
end

function statics.loadPolicyFile()
end

function statics.showSettings()
end

Bridge.Security = { statics = statics }

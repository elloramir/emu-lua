-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.system.LoaderContext: how a Loader is to load. Only its applicationDomain is used, by
-- flash/display/loader.lua: the classes of the file go into that domain.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/system/LoaderContext.html
local NULL = AVMValues.NULL

local init

function init(this, checkPolicyFile, applicationDomain, securityDomain)
    this.checkPolicyFile = checkPolicyFile or false
    this.applicationDomain = applicationDomain or NULL
    this.securityDomain = securityDomain or NULL
end

Bridge.LoaderContext = {
    init = init,
    slots = {
        checkPolicyFile = { "Boolean", false }, applicationDomain = { "object", NULL },
        securityDomain = { "object", NULL }, allowCodeImport = { "Boolean", true },
        allowLoadBytesCodeExecution = { "Boolean", true }, parameters = { "object", NULL },
        imageDecodingPolicy = { "String", "onDemand" },
        requestedContentParent = { "object", NULL },
    },
}

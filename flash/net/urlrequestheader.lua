-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.net.URLRequestHeader: one line of URLRequest.requestHeaders.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/net/URLRequestHeader.html

local init

function init(this, name, value)
    this.name, this.value = name or "", value or ""
end

Bridge.URLRequestHeader = {
    init = init,
    slots = { name = { "String", "" }, value = { "String", "" } },
}

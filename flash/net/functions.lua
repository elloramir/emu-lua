-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The functions of the package flash.net.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/net/package.html
local onSent

-- Opens the browser. Only for the addresses of the web: any other could start a program.
function Bridge.navigateToURL(_, request)
    local url = request.url
    if url:find("^https?://") then
        love.system.openURL(url)
    end
end

-- Only the method of the request is sent: its data and its headers are not.
function Bridge.sendToURL(_, request)
    Http.request(request.url, { method = request.method }, onSent)
end

-- Does nothing: writeObject keeps a copy of the object, which already knows its class.
function Bridge.registerClassAlias()
end

function Bridge.getClassByAlias(_, name)
    return AVMNatives.package("flash.utils").getDefinitionByName(nil, name)
end

-- Nobody waits for the answer of sendToURL.
function onSent()
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Namespace and QName of ActionScript. The two are only ever compared or printed: the names in the
-- bytecode were already resolved when it was compiled.
-- References: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/Namespace.html
-- and https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/QName.html
local qnameMethods = {}

local initNamespace, initQName

-- Namespace(uri) or Namespace(prefix, uri)
function initNamespace(this, prefix, uri)
    this.uri = uri or prefix or ""
end

-- QName(name) or QName(uri, name)
function initQName(this, uri, name)
    this.uri = uri or ""
    this.localName = name or uri or ""
end

function qnameMethods.toString(this)
    return this.localName
end

AVMNatives.define({
    name = "Namespace",
    init = initNamespace,
})

AVMNatives.define({
    name = "QName",
    init = initQName,
    methods = qnameMethods,
})

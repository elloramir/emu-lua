-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- What only XML has (E4X): xml..name, and the values put into a literal, <a b={c}>{d}</a>. The
-- compiler of ActionScript writes a literal as texts added together, with these two escapes.
-- xml.@name is a property, in avm/emit/property.lua.
local emit = AVMEmitter.opcodes

function emit.getdescendants(writer, ins, unit)
    local multiname = unit:multiname(ins.a)
    local key = AVMNames.popKey(writer, multiname)
    local obj = writer:pop()
    local isAttribute = tostring(multiname.isAttribute == true)
    writer:push(("rt.descendants(%s, %s, %s)"):format(obj, key, isAttribute), "object")
end

function emit.esc_xelem(writer)
    local value = writer:pop()
    writer:push(("rt.escapeXML(%s, false)"):format(value), "str")
end

function emit.esc_xattr(writer)
    local value = writer:pop()
    writer:push(("rt.escapeXML(%s, true)"):format(value), "str")
end

-- `default xml namespace`: names here have no namespaces.
function emit.dxnslate(writer)
    writer:pop()
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The text of an XML: from a text to its nodes and back. What a node has is in avm/classes/xml.lua.
-- Namespaces are left out: `a:b` is an element called "a:b".
-- References: https://ecma-international.org/publications-and-standards/standards/ecma-357/ (E4X)
-- and https://github.com/ruffle-rs/ruffle/blob/master/core/src/avm2/e4x.rs
AVMXMLText = {}

local text = AVMValues.text

local INDENT = "  "

local ENTITIES = { lt = "<", gt = ">", amp = "&", quot = '"', apos = "'" }
local TEXT_ESCAPES = { ["<"] = "&lt;", [">"] = "&gt;", ["&"] = "&amp;" }
local ATTRIBUTE_ESCAPES = { ["<"] = "&lt;", ["&"] = "&amp;", ['"'] = "&quot;" }

local readTag, readElement, readAttributes, readCharacterData, addText, startsAt, pastOf
local fail, trimmed, unescape, decodeEntity
local writeElement

-- The nodes at the top of a text, as a list. With `keepsSpaces` the texts stay as they are written,
-- even the ones of white space only.
function AVMXMLText.read(source, keepsSpaces)
    local top = AVMXML.newNode("element", "") -- holds them, and is thrown away
    local open = { top } -- the elements that were not closed yet, the last one being the inner
    local at = 1
    while at <= #source do
        -- the text up to the next tag
        local tag = source:find("<", at, true)
        local between = source:sub(at, (tag or #source + 1) - 1)
        if not keepsSpaces then
            between = trimmed(between)
        end
        if between ~= "" then
            addText(open[#open], unescape(between))
        end
        if not tag then
            break
        end
        at = readTag(source, tag, open)
    end
    if #open > 1 then
        fail()
    end
    return top.__children
end

-- The text of a node, with a line for each element when there are some inside it.
function AVMXMLText.write(node, margin)
    if node.__kind == "element" then
        return writeElement(node, margin)
    end
    local value = node.__value or ""
    if node.__kind == "attribute" then
        return margin .. AVMXMLText.escapeAttribute(value)
    end
    return margin .. AVMXMLText.escape(value)
end

function AVMXMLText.escape(value)
    return (text(value):gsub("[<>&]", TEXT_ESCAPES))
end

function AVMXMLText.escapeAttribute(value)
    return (text(value):gsub('[<&"]', ATTRIBUTE_ESCAPES))
end

-- Whether a node prints as its text alone.
function AVMXMLText.isSimple(node)
    for _, child in ipairs(node.__children) do
        if child.__kind == "element" then
            return false
        end
    end
    return true
end

-- The text in a node, not looking into the elements inside it.
function AVMXMLText.textOf(node)
    if node.__value then
        return node.__value
    end
    local parts = {}
    for _, child in ipairs(node.__children) do
        if child.__kind == "text" then
            parts[#parts + 1] = child.__value
        end
    end
    return table.concat(parts)
end

-- Reads what the "<" at `at` starts, and answers the position after it.
function readTag(source, at, open)
    if startsAt(source, "<!--", at) then
        return pastOf(source, "-->", at)
    elseif startsAt(source, "<![CDATA[", at) then
        return readCharacterData(source, at, open[#open])
    elseif startsAt(source, "<?", at) or startsAt(source, "<!", at) then
        return pastOf(source, ">", at)
    elseif startsAt(source, "</", at) then
        -- the name is not checked: it closes the last one that is open
        if #open == 1 then
            AVMRuntime.throw("TypeError", 1085, "The element type must be terminated.")
        end
        open[#open] = nil
        return pastOf(source, ">", at)
    end
    return readElement(source, at, open)
end

function readElement(source, at, open)
    local name, after = source:match("^<([^%s/>]+)()", at)
    local node, parent = AVMXML.newNode("element", name), open[#open]
    if #open > 1 then
        node.__parent = parent
    end
    table.insert(parent.__children, node)

    local isClosed, stop = readAttributes(node, source, after)
    if not isClosed then
        open[#open + 1] = node
    end
    return stop
end

-- Reads up to the end of a tag: whether the tag closes itself, and the position after it.
function readAttributes(node, source, at)
    while true do
        at = source:find("%S", at) or #source + 1
        local close = source:match("^/?>", at)
        if close then
            return close == "/>", at + #close
        end

        -- name="value" or name='value'
        local name, quote, after = source:match("^([^%s=/>]+)%s*=%s*([\"'])()", at)
        if not name then
            fail()
        end
        local stop = source:find(quote, after, true) or #source + 1
        local attribute = AVMXML.newNode("attribute", name, unescape(source:sub(after, stop - 1)))
        attribute.__parent = node
        table.insert(node.__attributes, attribute)
        at = stop + 1
    end
end

-- <![CDATA[ text as it is, where < and & mean nothing ]]>
function readCharacterData(source, at, parent)
    local first = at + #"<![CDATA["
    local stop = source:find("]]>", at, true) or #source + 1
    addText(parent, source:sub(first, stop - 1))
    return pastOf(source, "]]>", at)
end

function addText(parent, value)
    local node = AVMXML.newNode("text", nil, value)
    node.__parent = parent
    table.insert(parent.__children, node)
end

function startsAt(source, prefix, at)
    return source:sub(at, at + #prefix - 1) == prefix
end

-- The position after the next `mark`, or after everything when there is none.
function pastOf(source, mark, at)
    local _, last = source:find(mark, at, true)
    return (last or #source) + 1
end

function fail()
    AVMRuntime.throw("TypeError", 1090, "XML parser failure: element is malformed.")
end

function trimmed(value)
    return value:match("^%s*(.-)%s*$")
end

function unescape(value)
    return (value:gsub("&(#?[xX]?%w+);", decodeEntity))
end

-- "lt", "#233" or "#xe9". One that is not known stays as it was, which is what nil tells gsub.
function decodeEntity(name)
    local digits = name:match("^#(%d+)$")
    if digits then
        return utf8.char(tonumber(digits))
    end
    digits = name:match("^#[xX](%x+)$")
    if digits then
        return utf8.char(tonumber(digits, 16))
    end
    return ENTITIES[name]
end

function writeElement(node, margin)
    local head = { margin, "<", node.__name }
    for _, attribute in ipairs(node.__attributes) do
        head[#head + 1] = (' %s="%s"'):format(attribute.__name,
            AVMXMLText.escapeAttribute(attribute.__value))
    end
    head = table.concat(head)

    if #node.__children == 0 then
        return head .. "/>"
    end
    if AVMXMLText.isSimple(node) then
        local inside = AVMXMLText.escape(AVMXMLText.textOf(node))
        return ("%s>%s</%s>"):format(head, inside, node.__name)
    end

    local lines = { head .. ">" }
    for _, child in ipairs(node.__children) do
        lines[#lines + 1] = AVMXMLText.write(child, margin .. INDENT)
    end
    lines[#lines + 1] = margin .. "</" .. node.__name .. ">"
    return table.concat(lines, "\n")
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.xml.XMLDocument: the top of a tree of XMLNode, and what reads one from a text. The reader
-- is the one of XML (avm/classes/xmltext.lua). The XML declaration and the doctype are not kept.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/xml/XMLDocument.html

local NULL = AVMValues.NULL
local text = AVMValues.text

local ELEMENT, TEXT = 1, 3 -- XMLNodeType

local xml = AVMNatives.package("flash.xml")

local methods = {}

local init, nodeOf

function methods.createElement(_, name)
    return AVMClass.construct(xml.XMLNode, ELEMENT, text(name))
end

function methods.createTextNode(_, value)
    return AVMClass.construct(xml.XMLNode, TEXT, text(value))
end

function methods.parseXML(this, source)
    this.childNodes.length = 0
    this.childNodes = AVMArray.empty()
    for _, node in ipairs(AVMXMLText.read(text(source), true)) do
        local child = nodeOf(this, node)
        if child then
            this:appendChild(child)
        end
    end
end

function init(this, source)
    getmetatable(xml.XMLNode).instance.init(this, ELEMENT, NULL)
    if source ~= nil and source ~= NULL then
        methods.parseXML(this, source)
    end
end

-- The XMLNode of a node of the reader, or nil for white space that the document ignores.
function nodeOf(document, node)
    if node.__kind == "text" then
        if document.ignoreWhite and not node.__value:find("%S") then
            return nil
        end
        return methods.createTextNode(document, node.__value)
    end

    local element = methods.createElement(document, node.__name)
    for _, attribute in ipairs(node.__attributes) do
        element.attributes[attribute.__name] = attribute.__value
    end
    for _, inner in ipairs(node.__children) do
        local child = nodeOf(document, inner)
        if child then
            element:appendChild(child)
        end
    end
    return element
end

Bridge.XMLDocument = {
    init = init,
    methods = methods,
    slots = { ignoreWhite = { "Boolean", false } },
}

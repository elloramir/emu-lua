-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.xml.XMLNode: a node of the XML tree of ActionScript 2, an element or a text. It is not the
-- XML of E4X (avm/classes/xml.lua). What is inside a node is in its Array `childNodes`, which
-- changes as the node does.
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/xml/XMLNode.html

local NULL = AVMValues.NULL
local text = AVMValues.text

local ELEMENT, TEXT = 1, 3 -- XMLNodeType

local methods, getters = {}, {}

local init, childAt, indexOf, markupOf, attributesMarkup

function methods.appendChild(this, child)
    methods.removeNode(child)
    local list = this.childNodes
    list[list.length] = child
    list.length = list.length + 1
    child.parentNode = this
end

function methods.insertBefore(this, child, before)
    methods.removeNode(child)
    local list = this.childNodes
    local at = indexOf(list, before)
    if not at then
        return
    end
    for i = list.length, at + 1, -1 do
        list[i] = list[i - 1]
    end
    list[at] = child
    list.length = list.length + 1
    child.parentNode = this
end

-- Takes the node out of its parent.
function methods.removeNode(this)
    local parent = this.parentNode
    if parent == NULL then
        return
    end
    local list = parent.childNodes
    for i = indexOf(list, this), list.length - 2 do
        list[i] = list[i + 1]
    end
    list[list.length - 1] = nil
    list.length = list.length - 1
    this.parentNode = NULL
end

function methods.hasChildNodes(this)
    return this.childNodes.length > 0
end

function methods.cloneNode(this, isDeep)
    local value = this.nodeType == ELEMENT and this.nodeName or this.nodeValue
    local copy = AVMClass.construct(AVMNatives.package("flash.xml").XMLNode, this.nodeType, value)

    local target, position, isThere = AVMRuntime.nextItem(this.attributes, 0)
    while isThere do
        local name = AVMRuntime.itemName(position)
        copy.attributes[name] = AVMRuntime.itemValue(target, position)
        target, position, isThere = AVMRuntime.nextItem(target, position)
    end

    if not isDeep then
        return copy
    end
    for i = 0, this.childNodes.length - 1 do
        methods.appendChild(copy, methods.cloneNode(this.childNodes[i], true))
    end
    return copy
end

function methods.toString(this)
    return markupOf(this)
end

function getters.firstChild(this)
    return childAt(this, 0)
end

function getters.lastChild(this)
    return childAt(this, this.childNodes.length - 1)
end

function getters.nextSibling(this)
    local parent = this.parentNode
    if parent == NULL then
        return NULL
    end
    return childAt(parent, indexOf(parent.childNodes, this) + 1)
end

function getters.previousSibling(this)
    local parent = this.parentNode
    if parent == NULL then
        return NULL
    end
    return childAt(parent, indexOf(parent.childNodes, this) - 1)
end

-- `value` is the name of an element, or the text of a text node.
function init(this, nodeType, value)
    this.nodeType = nodeType
    if value == nil then
        value = NULL
    end
    if nodeType == ELEMENT then
        this.nodeName = value
    else
        this.nodeValue = value
    end
    this.attributes = AVMClass.construct(AVMNatives.Object)
    this.childNodes = AVMArray.empty()
end

function childAt(node, index)
    return node.childNodes[index] or NULL
end

function indexOf(list, node)
    for i = 0, list.length - 1 do
        if list[i] == node then
            return i
        end
    end
end

-- A document is an element without a name: only what is inside it is written.
function markupOf(node)
    if node.nodeType == TEXT then
        return AVMXMLText.escape(node.nodeValue)
    end

    local parts = {}
    for i = 0, node.childNodes.length - 1 do
        parts[#parts + 1] = markupOf(node.childNodes[i])
    end
    local inside = table.concat(parts)
    if node.nodeName == NULL then
        return inside
    end

    local head = "<" .. text(node.nodeName) .. attributesMarkup(node.attributes)
    if inside == "" then
        return head .. " />"
    end
    return head .. ">" .. inside .. "</" .. text(node.nodeName) .. ">"
end

function attributesMarkup(attributes)
    local parts = {}
    local target, position, isThere = AVMRuntime.nextItem(attributes, 0)
    while isThere do
        local name = text(AVMRuntime.itemName(position))
        local value = AVMXMLText.escapeAttribute(AVMRuntime.itemValue(target, position))
        parts[#parts + 1] = (' %s="%s"'):format(name, value)
        target, position, isThere = AVMRuntime.nextItem(target, position)
    end
    return table.concat(parts)
end

Bridge.XMLNode = {
    init = init,
    methods = methods,
    getters = getters,
    slots = {
        nodeType = { "uint", 0 },
        nodeName = { "String", NULL },
        nodeValue = { "String", NULL },
        attributes = { nil, NULL },
        childNodes = { nil, NULL },
        parentNode = { nil, NULL },
    },
}

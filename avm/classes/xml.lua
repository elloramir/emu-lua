-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- XML and XMLList of ActionScript (E4X), the common part of them: going through elements and
-- attributes, and adding children. Their text is read and written in avm/classes/xmltext.lua.
--
-- What a name of a script means on one of these is not a field but a search in the children, so
-- their metatable answers everything (AVMXML.get). What they hold is in fields that start with
-- "__":
--   XML        __kind ("element", "text" or "attribute"), __name, __value,
--              __attributes (list of XML), __children (list of XML), __parent
--   XMLList    __items (list of XML)
-- The functions that take an `object` take any of the two: one XML counts as a list of itself.
-- References: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/XML.html,
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/XMLList.html
-- and https://ecma-international.org/publications-and-standards/standards/ecma-357/
AVMXML = {}

local NULL = AVMValues.NULL
local HIDDEN_PREFIX = AVMValues.HIDDEN_PREFIX
local text = AVMValues.text

-- The settings of the player's XML reader and printer. Scripts can use them; this code ignores
-- them.
local SETTINGS = {
    ignoreWhitespace = true, ignoreComments = true, ignoreProcessingInstructions = true,
    prettyPrinting = true, prettyIndent = 2,
}

local methods = {} -- of both classes

-- name -> a method of String that runs on the text of an XML
local textMethods = {}

local XMLClass -- set at the end of the file
local nodeTraits, listTraits -- of XML and of XMLList, once they are defined

local newList, itemsOf, single, childrenThat, childrenNamed, isAny, isText, isElementNamed
local addDescendants, nodesFrom, findProperty, onText, makeNode, makeList, finishTraits

-- The property `name` of an XML or an XMLList: an index, an attribute, or the children of that
-- name.
function AVMXML.get(object, name)
    if type(name) == "number" or (type(name) == "string" and name:find("^%d+$")) then
        return itemsOf(object)[tonumber(name) + 1]
    end
    if type(name) == "string" and name:sub(1, 1) == "@" then
        return AVMXML.attribute(object, name:sub(2))
    end
    return childrenNamed(object, text(name))
end

function AVMXML.has(object, name)
    name = text(name)
    if name:sub(1, 1) == "@" then
        return #AVMXML.attribute(object, name:sub(2)).__items > 0
    end
    if name:find("^%d+$") then
        return itemsOf(object)[tonumber(name) + 1] ~= nil
    end
    return #childrenNamed(object, name).__items > 0
end

-- xml.name = value: the text of the child, which is made when there is none. When the value is
-- an XML, the children with that name are removed and it goes after all the ones that are left.
function AVMXML.set(object, name, value)
    if type(name) == "string" and name:sub(1, #HIDDEN_PREFIX) == HIDDEN_PREFIX then
        rawset(object, name, value)
        return
    end
    local parent = single(object)
    if not parent then
        return
    end

    if AVMValues.isXML(value) then
        AVMXML.delete(parent, name)
        for _, item in ipairs(itemsOf(value)) do
            methods.appendChild(parent, item)
        end
        return
    end

    local child = childrenNamed(parent, text(name)).__items[1]
    if not child then
        child = AVMXML.newNode("element", text(name))
        child.__parent = parent
        table.insert(parent.__children, child)
    end
    child.__children = { AVMXML.newNode("text", nil, text(value)) }
end

function AVMXML.delete(object, name)
    name = text(name)
    for _, node in ipairs(itemsOf(object)) do
        for i = #node.__children, 1, -1 do
            if isElementNamed(node.__children[i], name) then
                table.remove(node.__children, i)
            end
        end
    end
    return true
end

-- xml.@name, all of them with "*"
function AVMXML.attribute(object, name)
    name = text(name)
    local isEvery = name == "*" or name == ""
    local found = {}
    for _, node in ipairs(itemsOf(object)) do
        for _, attribute in ipairs(node.__attributes) do
            if isEvery or attribute.__name == name then
                found[#found + 1] = attribute
            end
        end
    end
    return newList(found)
end

function AVMXML.setAttribute(object, name, value)
    local node = single(object)
    for _, attribute in ipairs(node.__attributes) do
        if attribute.__name == text(name) then
            attribute.__value = text(value)
            return
        end
    end
    local attribute = AVMXML.newNode("attribute", text(name), text(value))
    attribute.__parent = node
    table.insert(node.__attributes, attribute)
end

-- xml..name, or xml..@name
function AVMXML.descendants(object, name, isAttribute)
    local found = {}
    for _, node in ipairs(itemsOf(object)) do
        addDescendants(found, node, text(name), isAttribute)
    end
    return newList(found)
end

-- What a + b gives: a list with both.
function AVMXML.join(a, b)
    local items = {}
    for _, list in ipairs({ itemsOf(a), itemsOf(b) }) do
        for _, item in ipairs(list) do
            items[#items + 1] = item
        end
    end
    return newList(items)
end

-- What a loop goes through, as AVMRuntime.nextItem wants it: the items of the list. `areNotFields`
-- says that the names are not fields of the object, to be looked for there.
function AVMXML.iterator(object)
    local items, names = itemsOf(object), {}
    for i = 1, #items do
        names[i] = text(i - 1)
    end
    return { names = names, values = items, at = 0, areNotFields = true }
end

-- `value` as a text that can go inside an XML.
function AVMXML.escape(value, isAttribute)
    if isAttribute then
        return AVMXMLText.escapeAttribute(value)
    end
    if AVMValues.isXML(value) then
        return methods.toXMLString(value)
    end
    return AVMXMLText.escape(value)
end

function AVMXML.newNode(kind, name, value)
    return setmetatable({
        __kind = kind, __name = name, __value = value, __attributes = {}, __children = {},
    }, nodeTraits)
end

-- The methods of both. They are also what hides a child with one of these names.

-- Elements with only text print it alone; the others print as XML.
function methods.toString(this)
    local parts, isEveryOneSimple = {}, true
    for i, node in ipairs(itemsOf(this)) do
        if AVMXMLText.isSimple(node) then
            parts[i] = AVMXMLText.textOf(node)
        else
            parts[i] = AVMXMLText.write(node, "")
            isEveryOneSimple = false
        end
    end
    return table.concat(parts, isEveryOneSimple and "" or "\n")
end

function methods.toXMLString(this)
    local parts = {}
    for i, node in ipairs(itemsOf(this)) do
        parts[i] = AVMXMLText.write(node, "")
    end
    return table.concat(parts, "\n")
end

function methods.valueOf(this)
    return this
end

function methods.length(this)
    return #itemsOf(this)
end

function methods.attribute(this, name)
    return AVMXML.attribute(this, name)
end

function methods.attributes(this)
    return AVMXML.attribute(this, "*")
end

-- By its index or by its name.
function methods.child(this, name)
    local child = type(name) == "number" and methods.children(this)[name]
    return child or childrenNamed(this, text(name))
end

function methods.children(this)
    return childrenThat(this, isAny)
end

function methods.elements(this, name)
    return childrenNamed(this, name and text(name) or "*")
end

function methods.descendants(this, name)
    return AVMXML.descendants(this, name or "*", false)
end

function methods.text(this)
    return childrenThat(this, isText)
end

function methods.parent(this)
    local node = single(this)
    return node and node.__parent or nil
end

function methods.name(this)
    local node = single(this)
    return node and node.__name or NULL
end

methods.localName = methods.name

function methods.setName(this, name)
    single(this).__name = text(name)
end

function methods.nodeKind(this)
    return single(this).__kind
end

-- Its place in its parent, -1 without one.
function methods.childIndex(this)
    local node = single(this)
    local parent = node.__parent
    for i, child in ipairs(parent and parent.__children or {}) do
        if child == node then
            return i - 1
        end
    end
    return -1
end

function methods.hasSimpleContent(this)
    local items = itemsOf(this)
    return #items == 0 or (#items == 1 and AVMXMLText.isSimple(items[1]))
end

function methods.hasComplexContent(this)
    return not methods.hasSimpleContent(this)
end

function methods.appendChild(this, value)
    local node = single(this)
    for _, child in ipairs(nodesFrom(value)) do
        child.__parent = node
        table.insert(node.__children, child)
    end
    return this
end

function methods.prependChild(this, value)
    local node = single(this)
    for i, child in ipairs(nodesFrom(value)) do
        child.__parent = node
        table.insert(node.__children, i, child)
    end
    return this
end

function methods.copy(this)
    return AVMClass.construct(XMLClass, methods.toXMLString(this))
end

function methods.normalize(this)
    return this
end

function methods.hasOwnProperty(this, name)
    return AVMXML.has(this, name)
end

function newList(items)
    return setmetatable({ __items = items }, listTraits)
end

-- The nodes of any of the two, as a Lua list.
function itemsOf(object)
    return rawget(object, "__items") or { object }
end

function single(object)
    return itemsOf(object)[1]
end

-- The children for which `test(child, name)` is true.
function childrenThat(object, test, name)
    local found = {}
    for _, node in ipairs(itemsOf(object)) do
        for _, child in ipairs(node.__children) do
            if test(child, name) then
                found[#found + 1] = child
            end
        end
    end
    return newList(found)
end

function childrenNamed(object, name)
    return childrenThat(object, isElementNamed, name)
end

function isAny()
    return true
end

function isText(node)
    return node.__kind == "text"
end

function isElementNamed(node, name)
    return node.__kind == "element" and (name == "*" or node.__name == name)
end

function addDescendants(found, node, name, isAttribute)
    if isAttribute then
        for _, attribute in ipairs(AVMXML.attribute(node, name).__items) do
            found[#found + 1] = attribute
        end
    end
    for _, child in ipairs(node.__children) do
        if not isAttribute and isElementNamed(child, name) then
            found[#found + 1] = child
        end
        addDescendants(found, child, name, isAttribute)
    end
end

-- What is added to an XML, as a list of nodes.
function nodesFrom(value)
    if AVMValues.isXML(value) then
        return itemsOf(value)
    end
    return { AVMXML.newNode("text", nil, text(value)) }
end

-- The __index of both classes: methods first, as compiled code calls them by name; a child that is
-- called as one of them is found by xml.child("text").
function findProperty(object, name)
    if type(name) == "string" and name:sub(1, #HIDDEN_PREFIX) == HIDDEN_PREFIX then
        return nil
    end
    return methods[name] or textMethods[name] or AVMXML.get(object, name)
end

-- A method of String for an XML, as in xml.@name.split(","). There is a function for each one.
function onText(method)
    return function(this, ...)
        return method(text(this), ...)
    end
end

-- XML(value): the first element of the text, or whatever there is when it has none.
function makeNode(value)
    if AVMValues.isXML(value) then
        return single(value) or AVMXML.newNode("text", nil, "")
    end
    if value == nil or value == NULL then
        return AVMXML.newNode("text", nil, "")
    end
    local nodes = AVMXMLText.read(text(value))
    for _, node in ipairs(nodes) do
        if node.__kind == "element" then
            return node
        end
    end
    return nodes[1] or AVMXML.newNode("text", nil, "")
end

function makeList(value)
    if AVMValues.isXML(value) then
        return newList(itemsOf(value))
    end
    if value == nil or value == NULL then
        return newList({})
    end
    return newList(AVMXMLText.read(text(value)))
end

-- The traits of the class, with the metatable that answers everything. No name is of the class, as
-- a child can have any.
function finishTraits(class)
    local traits = AVMClass.traitsOf(class)
    traits.__index = findProperty
    traits.kinds = {}
    return traits
end

for name, method in pairs(AVMString) do
    textMethods[name] = onText(method)
end

XMLClass = AVMNatives.define({
    name = "XML",
    isXML = true,
    make = makeNode,
    call = AVMClass.construct,
    methods = methods,
    statics = SETTINGS,
})

local XMLListClass = AVMNatives.define({
    name = "XMLList",
    isXML = true,
    make = makeList,
    call = AVMClass.construct,
    methods = methods,
})

nodeTraits = finishTraits(XMLClass)
listTraits = finishTraits(XMLListClass)

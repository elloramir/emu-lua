-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The node that the keys go to: Stage.focus of the scripts. The tab key takes it from one input
-- field to the next.
Focus = { current = nil }

local NULL = AVMValues.NULL

local objectOf, collectFields, isBefore

-- `node` can be nil, for none.
function Focus.set(node)
    local old = Focus.current
    if old == node then
        return
    end
    Focus.current = node
    if TextEditing.isField(old) then
        TextEditing.leave(old)
    end
    if TextEditing.isField(node) then
        TextEditing.enter(node)
    end
    -- each one hears which is the other: a list stays open while the focus goes to its own items
    if old and old.script then
        Events.fire(old.script, "FocusEvent", "focusOut", true, { relatedObject = objectOf(node) })
    end
    if node and node.script then
        Events.fire(node.script, "FocusEvent", "focusIn", true, { relatedObject = objectOf(old) })
    end
end

function objectOf(node)
    if not node then
        return NULL
    end
    return Script.of(node)
end

-- The input field that the tab key goes to from `node`: `step` is 1 for the one after it and -1 for
-- the one before, and they go round. Nil when there is none.
function Focus.fieldAfter(stage, node, step)
    local fields = {}
    collectFields(stage, fields)
    table.sort(fields, isBefore)
    for i, field in ipairs(fields) do
        if field.node == node then
            return fields[(i - 1 + step) % #fields + 1].node
        end
    end
    return fields[1] and fields[1].node
end

-- Adds to `fields` the visible input fields of `node` and of all below it.
function collectFields(node, fields)
    if not node.visible then
        return
    end
    if TextEditing.isInput(node) and node.tabEnabled ~= false then
        local x, y = node:localToGlobal(node.x0, node.y0)
        local index = node.script and node.script.tabIndex or -1
        fields[#fields + 1] = { node = node, index = index, x = x, y = y }
    end
    if node.children then
        for _, child in ipairs(node.children) do
            collectFields(child, fields)
        end
    end
end

-- By tabIndex, then from the top down and from the left.
function isBefore(a, b)
    if a.index ~= b.index then
        return a.index < b.index
    end
    if a.y ~= b.y then
        return a.y < b.y
    end
    return a.x < b.x
end

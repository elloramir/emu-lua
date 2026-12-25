-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Makes the far jumps of a long method in steps. A jump of LuaJIT spans 32768 of its instructions,
-- and a line of compiled code is up to a dozen of them, so loadstring refuses a goto that is too
-- far from its label ("control structure too long").
--
-- Every MAX_JUMP lines there can be a landing: a place that the code goes around, with a label for
-- each jump that passes over it. With a jump from line 100 to L9, at line 6000, there is this after
-- line 2500, and the same after line 5000 with L9_2 and a goto to L9:
--   goto Skip1
--   ::L9_1::
--   x = nil goto L9_2
--   ::Skip1::
AVMLongJumps = {}

local MAX_JUMP = 2500 -- lines

local findLabels, stepOver, writeLanding

-- Changes `lines`, the source of a function with at most one label or one goto in each line, in
-- place.
function AVMLongJumps.cut(lines)
    if #lines <= MAX_JUMP then
        return
    end

    local lineOf = findLabels(lines)
    local landings = {} -- number of a landing -> { label = true } for the jumps that use it
    for i, line in ipairs(lines) do
        local label = line:match("goto (L%d+)")
        local target = label and lineOf[label]
        if target and math.abs(target - i) > MAX_JUMP then
            lines[i] = line:gsub("goto L%d+", "goto " .. stepOver(landings, label, i, target))
        end
    end

    for number, labels in pairs(landings) do
        local at = number * MAX_JUMP
        lines[at] = writeLanding(landings, number, labels, lines[at], lineOf)
    end
end

function findLabels(lines)
    local lineOf = {}
    for i, line in ipairs(lines) do
        local label = line:match("^::(L%d+)::$")
        if label then
            lineOf[label] = i
        end
    end
    return lineOf
end

-- The label that a jump from line `from` to `label`, at line `target`, goes to first. Notes the
-- landings on all of its way.
function stepOver(landings, label, from, target)
    if math.abs(target - from) <= MAX_JUMP then
        return label
    end

    -- the next landing in the direction of the target
    local number
    if target > from then
        number = math.floor(from / MAX_JUMP) + 1
    else
        number = math.ceil(from / MAX_JUMP) - 1
    end
    landings[number] = landings[number] or {}
    landings[number][label] = true
    stepOver(landings, label, number * MAX_JUMP, target)
    return label .. "_" .. number
end

-- What goes in the place of `line`: the line itself and the landing after it.
function writeLanding(landings, number, labels, line, lineOf)
    local code = { line, ("goto Skip%d"):format(number) }
    for label in pairs(labels) do
        local nextLabel = stepOver(landings, label, number * MAX_JUMP, lineOf[label])
        code[#code + 1] = ("::%s_%d::"):format(label, number)
        -- with nothing before the goto, Lua would send the first jump straight to the last label
        code[#code + 1] = "x = nil goto " .. nextLabel
    end
    code[#code + 1] = ("::Skip%d::"):format(number)
    return table.concat(code, "\n")
end

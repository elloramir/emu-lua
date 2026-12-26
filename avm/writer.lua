-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The Lua source of a method while avm/compiler.lua and the files of avm/emit/ write it: its lines,
-- the helpers it uses, and what is known of every slot of the operand stack.
--
-- Slot n of the stack (from 1) is the local s<n> and register n the local r<n>, or P[n] and R[n]
-- when the method holds them in tables.
--
-- push(expression) writes the line `s2 = r1` and remembers what the slot is. When the value is
-- taken off the stack right after, with nothing in between that could change it, the line is
-- blanked and the expression itself goes where the value was used: `r1 + 1` comes out as one
-- expression instead of three assignments. That is only for what depends on registers and constants
-- alone: reading a property can run code, so it stays in the line it was written in.
--
-- The kind of a value is what is known of its type:
--   "num"        a number              "int"       a number that is a 32-bit integer
--   "str"        a string              "text"      a string or null
--   "bool"       true or false         "null", "undefined"
--   "instance"   an object or null     "object"    anything but undefined
-- and nil when nothing is known. Its note says more of it, see avm/emit/names.lua.
AVMWriter = Object:extend()

-- An expression longer than this is not carried around: it stays in its slot.
local MAX_CARRIED = 160

-- A call with more arguments than this gets them from a table: Lua has 250 registers for all.
local MAX_ARGUMENTS = 100

local sameNote

function AVMWriter:new(hasRegisterTable, hasSlotTable)
    self.hasRegisterTable = hasRegisterTable
    self.hasSlotTable = hasSlotTable
    self.height = 0 -- slots of the stack in use where the code is now
    self.lines = {}
    self.usedWords = {}
    -- n -> { expression, line, registers, reads, kind, isAtom, note } of a live slot
    self.slots = {}
    self.registerKinds = {} -- the kind of what each register holds here
    self.registerNotes = {} -- and what else is known of it
    self.stored = {} -- register -> the one kind it is always given; false for more than one
    self.storedNotes = {} -- the same with the notes
    self.assumed, self.assumedNotes = {}, {} -- both, from a pass before this one
    -- the registers whose kind, or note, the code asked for when nothing was known of it
    self.unknown, self.unknownNotes = {}, {}

    -- of the method, filled by avm/compiler.lua
    self.registerCount, self.slotCount, self.scopeCount = 0, 0, 0
    self.hasTry = false
    self.regions = nil -- instruction -> the try blocks it is in, as a text; nil without any
end

function AVMWriter:line(template, ...)
    if select("#", ...) > 0 then
        template = template:format(...)
    end
    self.lines[#self.lines + 1] = template
end

-- Names of the runtime that the code uses are asked for with this, which declares them.
function AVMWriter:use(name)
    self.usedWords[name] = true
    return name
end

function AVMWriter:source()
    return table.concat(self.lines, "\n")
end

function AVMWriter:register(n)
    if self.hasRegisterTable then
        return "R[" .. n .. "]"
    end
    return "r" .. n
end

function AVMWriter:slot(n)
    if self.hasSlotTable then
        return "P[" .. n .. "]"
    end
    return "s" .. n
end

-- Puts the value of `expression` in the next slot. `options`:
--   isPure     it can be computed later instead: it only depends on `registers` and constants
--   isAtom     and it is a name or a constant: it can be written more than once
--   registers  { [n] = true }: registers in it
--   reads      the highest slot in it, nil for none
--   note       what else is known of it (see avm/emit/names.lua)
function AVMWriter:push(expression, kind, options)
    self.height = self.height + 1
    if expression == self:slot(self.height) then
        self:line("")
    else
        self:line("%s = %s", self:slot(self.height), expression)
    end
    local info = { line = #self.lines, kind = kind, note = options and options.note }
    if options and options.isPure and #expression <= MAX_CARRIED then
        info.expression = expression
        info.registers = options.registers
        info.reads = options.reads
        info.isAtom = options.isAtom
    end
    self.slots[self.height] = info
end

-- Pushes what was made of one or two values just popped; `first` and `second` are what pop()
-- answered last of each. It is carried when `isPure`, which is when making it runs no code of a
-- script, and when its operands last until then. It can read slot n, where the result goes, and the
-- ones under it, but nothing above, however deep in the expression: slot n+1 is reused by the next
-- push, before the result is computed.
function AVMWriter:pushResult(expression, kind, isPure, first, second)
    local reads = math.max(first and first.reads or 0, second and second.reads or 0)
    if not isPure or reads > self.height + 1 then
        self:push(expression, kind)
        return
    end

    -- it depends on the registers of both
    local registers = {}
    for _, info in ipairs({ first, second }) do
        for n in pairs(info.registers or {}) do
            registers[n] = true
        end
    end
    self:push(expression, kind, { isPure = true, registers = registers, reads = reads })
end

-- Takes the top of the stack: the code of its value (used once), its kind, and what is known of it.
function AVMWriter:pop()
    local n = self.height
    local info = self.slots[n] or {}
    self.slots[n] = nil
    self.height = n - 1
    if info.expression then
        self.lines[info.line] = ""
        return info.expression, info.kind, info
    end
    return self:slot(n), info.kind, { note = info.note, isAtom = true, reads = n }
end

-- The same, as a name or a constant, that can be written more than once.
function AVMWriter:popAtom()
    local info = self.slots[self.height]
    if info and info.expression and not info.isAtom then
        info.expression = nil
    end
    return self:pop()
end

-- The object of a property. Like popAtom, but a global object that was just found comes back as its
-- whole expression, and its line is erased: the caller goes by note.global and writes its own. It
-- is then not an atom.
function AVMWriter:popObject()
    local info = self.slots[self.height]
    if info and info.note and info.note.global then
        return self:pop()
    end
    return self:popAtom()
end

-- What the top slot holds, leaving it there, what is known of it, and the highest slot it reads.
function AVMWriter:top()
    local info = self.slots[self.height] or {}
    if info.expression and info.isAtom then
        return info.expression, info, info.reads
    end
    info.expression = nil -- it is read from the slot now, so the line that fills it has to stay
    return self:slot(self.height), info, self.height
end

-- Takes the `count` values on the top. Answers them as the arguments of a call, "s3, s4", and as a
-- table with the code of each. Both have the one that was on the top last.
function AVMWriter:popArguments(count)
    local values = {}
    for i = count, 1, -1 do
        values[i] = self:pop()
    end
    local list = table.concat(values, ", ")
    if count > MAX_ARGUMENTS then
        list = self:use("unpack") .. "({ " .. list .. " }, 1, " .. count .. ")"
    end
    return list, values
end

-- From here on nothing is carried: every live slot is where it says. For the places the code can
-- jump from.
function AVMWriter:settle()
    for n = 1, self.height do
        local info = self.slots[n]
        if info then
            info.expression = nil
        end
    end
end

-- A place that something jumps to: nothing is known of what is there, besides what is true of a
-- register everywhere.
function AVMWriter:forget(height)
    self.height = height
    self.slots = {}
    self.registerKinds = {}
    self.registerNotes = {}
end

function AVMWriter:registerKind(n)
    local kind = self.registerKinds[n] or self.assumed[n] or nil
    if not kind then
        self.unknown[n] = true
    end
    return kind
end

function AVMWriter:registerNote(n)
    local note = self.registerNotes[n] or self.assumedNotes[n] or nil
    if not note then
        self.unknownNotes[n] = true
    end
    return note
end

-- Whether another pass, assuming what this one found, would write something else: only when the
-- code asked for what was not known yet.
function AVMWriter:isDraft()
    for n in pairs(self.unknown) do
        if self.stored[n] then
            return true
        end
    end
    for n in pairs(self.unknownNotes) do
        if self.storedNotes[n] then
            return true
        end
    end
    return false
end

-- The note of the value just put in register `n`.
function AVMWriter:setRegisterNote(n, note)
    self.registerNotes[n] = note
    if self.storedNotes[n] == nil then
        self.storedNotes[n] = note or false
    elseif not sameNote(self.storedNotes[n], note) then
        self.storedNotes[n] = false
    end
end

function AVMWriter:setRegister(n, expression, kind)
    self:touch(n)
    self:line("%s = %s", self:register(n), expression)
    self:setRegisterKind(n, kind)
end

-- Register `n` is undefined from here on. Not a value like the others: `stored` keeps the kind of
-- what the code puts in it, so that one that is always an int is still known as one after this.
function AVMWriter:clearRegister(n)
    self:touch(n)
    self:line("%s = nil", self:register(n))
    self.registerKinds[n] = nil
    self.registerNotes[n] = nil
end

-- The kind of the value just put in register `n`.
function AVMWriter:setRegisterKind(n, kind)
    self.registerKinds[n] = kind
    local stored = self.stored[n]
    if stored == nil then
        self.stored[n] = kind or false
    elseif stored ~= kind then
        local areNumbers = AVMTypes.isNumber(stored) and AVMTypes.isNumber(kind)
        self.stored[n] = areNumbers and "num" or false
    end
end

-- Register `n` is about to change: what was to be read from it later is read now.
function AVMWriter:touch(n)
    for i = 1, self.height do
        local info = self.slots[i]
        if info and info.registers and info.registers[n] then
            info.expression = nil
        end
    end
end

-- Whether two notes, nil or false for none, are of the same class.
function sameNote(a, b)
    if a == b then
        return true
    end
    if not a or not b then
        return false
    end
    if a.type and a.type == b.type then
        return true
    end
    return a.traits ~= nil and a.traits == b.traits
end

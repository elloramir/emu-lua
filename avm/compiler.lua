-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Second step of running a method: from its instructions (avm/decoder.lua) to a Lua function, once,
-- the first time it is called. This file writes the function around the code: what it declares,
-- where its labels are, how it catches exceptions. avm/emitter.lua has what writes the code of each
-- instruction, avm/writer.lua holds it, and avm/unit.lua what is known of the method.
--
-- The AVM2 is a stack machine: `return a + 1` is getlocal_1, pushbyte 1, add, returnvalue. The
-- height of the stack before every instruction is known, so the stack does not have to exist when
-- the code runs: slot n of it is the local s<n> and register n the local r<n>. A push is an
-- assignment, a branch a goto, and LuaJIT compiles the result like code written by hand.
--
-- A method with try blocks has its registers in a table instead, R[n] (see TRY_FOOTER). One with
-- more registers and slots than a function can have as locals has both in tables: R[n] and P[n].
--
-- The code can be written twice. The first time finds out which registers only ever hold numbers,
-- or texts; the second one, knowing it, leaves out the conversions and checks they do not need.
-- When that would change nothing, the first is the last.
AVMCompiler = {}

-- registers and stack slots held as locals: Lua takes 200 a function, and the function has others
-- of its own
local MAX_LOCALS = 170

-- what a method uses besides those: two for passing values on. The scopes it pushes are locals too
local SCRATCH_LOCALS = "local x, y"

-- the flags of a method that asks for its arguments (abc file, method_info)
local NEED_ARGUMENTS = 0x01 -- all of them, as the array `arguments`
local NEED_REST = 0x04 -- those after its parameters, as an array: function(a, ...rest)

-- What the code can use by a short name, and where it comes from. Only the ones a method uses
-- become locals of its chunk, which saves the code a lookup each time. The code says rt.newClass,
-- rt.getSuper and the like in full: they are rare, or do so much that a lookup is nothing.
local HELPERS = {
    { "NULL",         "V.NULL" },
    { "NAN",          "rt.NAN" },
    { "HUGE",         "math.huge" },
    { "truthy",       "V.truthy" },
    { "number",       "V.number" },
    { "text",         "V.text" },
    { "coerceText",   "V.coerceText" },
    { "coerceObject", "V.coerceObject" },
    { "equals",       "V.equals" },
    { "ordered",      "V.ordered" },
    { "add",          "V.add" },
    { "modulo",       "V.modulo" },
    { "int",          "V.int" },
    { "uint",         "V.uint" },
    { "typeName",     "V.typeName" },
    { "unpack",       "unpack" },
    { "setmetatable", "setmetatable" },
    { "multiplyInts", "rt.multiplyInts" },
    { "set",          "rt.set" },
    { "bound",        "rt.bound" },
    { "getLate",      "rt.getLate" },
    { "setLate",      "rt.setLate" },
    { "getIndex",     "rt.getIndex" },
    { "setIndex",     "rt.setIndex" },
    { "getLength",    "rt.getLength" },
    { "textLength",   "AVMString.length" },
    { "keyOf",        "rt.keyOf" },
    { "getAttribute", "rt.getAttribute" },
    { "setAttribute", "rt.setAttribute" },
    { "hasProperty",  "rt.hasProperty" },
    { "delete",       "rt.delete" },
    { "call",         "rt.call" },
    { "construct",    "AVMClass.construct" },
    { "allocate",     "AVMClass.allocate" },
    { "holder",       "rt.holder" },
    { "definition",   "rt.definition" },
    { "findLate",     "rt.findLate" },
    { "asType",       "rt.asType" },
    { "isType",       "rt.isType" },
    { "nextItem",     "rt.nextItem" },
    { "itemName",     "rt.itemName" },
    { "itemValue",    "rt.itemValue" },
    { "throwValue",   "rt.throwValue" },
    { "ObjectTraits", "rt.ObjectTraits" },
    { "ArrayTraits",  "rt.ArrayTraits" },
    { "tobit",        "bit.tobit" },
    { "band",         "bit.band" },
    { "bor",          "bit.bor" },
    { "bxor",         "bit.bxor" },
    { "bnot",         "bit.bnot" },
    { "lshift",       "bit.lshift" },
    { "rshift",       "bit.rshift" },
    { "arshift",      "bit.arshift" },
}

-- What follows the code of a method with try blocks. The code is in a function of its own, `run`,
-- because catching an exception in Lua means leaving the function it was thrown in: `run` is
-- entered again at the handler, and the registers have to outlive it, hence the table. `pc` is the
-- instruction that was running, which tells the try block the exception came from.
local TRY_FOOTER = [[
end
local start, caught
while true do
local ok, result = pcall(run, start, caught)
if ok then return result end
start, caught = rt.handlerOf(unit, pc, result)
end]]

local CHUNK_NAME_SIZE = 59 -- characters of it that debug.getinfo gives

-- Name of a chunk -> the domain its code is in. Weak: while the code is there, so is its domain.
local domainsByName = setmetatable({}, { __mode = "v" })

local compile, writeMethod, highestOf, writeTryHeader, regionsOf, writeCode
local fillRegisters, fillParameter, takesArguments, takesRest
local prologue, declareHelpers, declareOuter, declareStorage, slotStorage, scratchStorage
local numberedNames

-- The domain of the script that is running, nil when there is none.
function AVMCompiler.callingDomain()
    local level = 2
    local info = debug.getinfo(level, "S")
    while info do
        local domain = domainsByName[info.short_src]
        if domain then
            return domain
        end
        level = level + 1
        info = debug.getinfo(level, "S")
    end
    return nil
end

-- The function that makes the function of `method` (of `data`, an Abc.read result):
--   factory(outer) -> f(this, ...)
-- `owner` are the traits of `this`, nil for a closure, `outer` the scope chain it is made with, and
-- `label` a name for messages. Every scope chain a method gets has the same shape, so the one given
-- here serves to look up names while compiling. An error when its code can not be made sense of.
function AVMCompiler.compile(...)
    -- LuaJIT would take as long to compile this compiler as it takes to run: no two methods go
    -- through it the same way. What was already compiled still runs as such.
    jit.off()
    local ok, factory = pcall(compile, ...)
    jit.on()
    if not ok then
        error(factory, 0)
    end
    return factory
end

function compile(domain, data, method, owner, outer, label)
    local decoded, problem = AVMDecoder.decode(data, method.body)
    if not decoded then
        error("unsupported code in " .. label .. ": " .. problem, 0)
    end

    -- the second pass is only for the kinds of the registers: most methods do well without it
    local unit = AVMUnit(domain, data, method, owner, outer, decoded)
    local writer = writeMethod(unit)
    if writer:isDraft() then
        writer = writeMethod(unit, writer)
    end
    local source = prologue(unit, writer) .. "\n" .. writer:source() .. "\nend"

    -- the name of the chunk also says whose code it is, for AVMCompiler.callingDomain
    local name = "=" .. label
    if domain.serial > 1 then
        name = name .. " @" .. domain.serial
    end
    domainsByName[name:sub(2, CHUNK_NAME_SIZE)] = domain
    local chunk, syntaxError = loadstring(source, name)
    if not chunk then
        error("bad compiled code in " .. label .. ": " .. syntaxError, 0)
    end
    unit:forgetSource()
    local super = owner and owner.super
    return chunk(AVMRuntime, AVMValues, unit, unit.values, unit.holders, super)
end

-- One pass over the code. `draft` is the writer of the pass before, nil in the first.
function writeMethod(unit, draft)
    -- register 0 is `this`, the parameters come after it, and then the rest or the arguments when
    -- it has them
    local method, decoded = unit.method, unit.decoded
    local registers = math.max(method.body.locals, method.params + 2)
    local slots = highestOf(decoded.heights) + 1 -- some instructions use one more on their way
    local hasTry = #decoded.handlers > 0

    -- the slots of a method with try blocks are locals of `run`, where no register is
    local besideSlots = hasTry and 0 or registers
    local writer = AVMWriter(hasTry or registers + slots > MAX_LOCALS,
        besideSlots + slots > MAX_LOCALS)
    writer.registerCount, writer.slotCount, writer.hasTry = registers, slots, hasTry
    writer.scopeCount = highestOf(decoded.scopes)
    if draft then
        writer.assumed, writer.assumedNotes = draft.stored, draft.storedNotes
    end

    fillRegisters(writer, method)
    if hasTry then
        writeTryHeader(writer, decoded.handlers)
        writer.regions = regionsOf(decoded)
    end
    writeCode(writer, decoded, unit)
    if hasTry then
        writer:line(TRY_FOOTER)
    end
    AVMLongJumps.cut(writer.lines)
    writer:line("end")
    return writer
end

-- The highest of the heights that each instruction has.
function highestOf(heights)
    local highest = 0
    for _, height in pairs(heights) do
        highest = math.max(highest, height)
    end
    return highest
end

-- `run(start, caught)` runs the code from its beginning, or from the handler `start` with the
-- exception it caught as the only value of the stack.
function writeTryHeader(writer, handlers)
    writer:line("local pc")
    writer:line("local function run(start, caught)")
    writer:line(scratchStorage(writer))
    writer:line(slotStorage(writer))
    for _, handler in ipairs(handlers) do
        local target = handler.target
        writer:line("if start == %d then %s = caught goto L%d end", target, writer:slot(1), target)
    end
end

-- Instruction -> a text that is the same for the ones inside the same try blocks: "1 3".
function regionsOf(decoded)
    local regions = {}
    for i = 1, #decoded.code do
        local inside = {}
        for index, handler in ipairs(decoded.handlers) do
            if i >= handler.from and i < handler.to then
                inside[#inside + 1] = index
            end
        end
        regions[i] = table.concat(inside, " ")
    end
    return regions
end

function writeCode(writer, decoded, unit)
    local code, heights = decoded.code, decoded.heights
    local region = nil
    for i, ins in ipairs(code) do
        -- an instruction no path gets to has no height: it is left out, but not its label, which
        -- others can name
        local height = heights[i]
        if decoded.targets[i] then
            writer:line("::L%d::", i)
            writer:forget(height or 0)
        end

        if height then
            -- which try blocks it is in, noted when it changes
            if writer.regions and (decoded.targets[i] or writer.regions[i] ~= region) then
                region = writer.regions[i]
                writer:line("pc = %d", i)
            end
            writer.height = height
            unit.depth = decoded.scopes[i]
            AVMEmitter.opcodes[ins.name](writer, ins, unit)
        end
    end

    -- the end of the code can be jumped to, and is a return
    writer:line("::L%d::", #code + 1)
end

-- The registers as a method finds them. The parameters of the function already are the first ones,
-- except in a method that asks for all its arguments: that one has only `...`.
function fillRegisters(writer, method)
    if takesArguments(method) or takesRest(method) then
        writer:line("%s = rt.arrayOf(...)", writer:register(method.params + 1))
    end
    if takesArguments(method) and method.params > 0 then
        local names = {}
        for i = 1, method.params do
            names[i] = writer:register(i)
        end
        writer:line("%s = ...", table.concat(names, ", "))
    end
    for i = 1, method.params do
        fillParameter(writer, method, i)
    end
end

-- Parameter `i` as the method wants it: converted to its type, or its default when it is not given.
function fillParameter(writer, method, i)
    local register, multiname = writer:register(i), method.types[i]
    local coerced, kind = AVMTypes.coerce(writer, register, nil, true, multiname)

    -- the defaults are of the last parameters
    local optional = method.optional or {}
    local default = optional[i - (method.params - #optional)]
    if default and default.value ~= nil then
        writer:line("if %s == nil then %s = %s", register, register,
            AVMCode.literal(default.value))
        if coerced ~= register then
            writer:line("else %s = %s", register, coerced)
        end
        writer:line("end")
    elseif coerced ~= register then
        writer:line("%s = %s", register, coerced)
    end

    writer:setRegisterKind(i, kind)
    if multiname then
        writer:setRegisterNote(i, AVMTypes.noteOf(multiname))
    end
end

-- Whether the register after the parameters gets the array of all the arguments, or of the rest.
function takesArguments(method)
    return bit.band(method.flags, NEED_ARGUMENTS) ~= 0
end

function takesRest(method)
    return bit.band(method.flags, NEED_REST) ~= 0
end

-- The head of the chunk: the helpers its code uses, and the function up to where its code starts.
-- It is written last, when what the code uses is known.
function prologue(unit, writer)
    local method = unit.method
    local head = { "local rt, V, unit, C, H, super = ..." }
    declareHelpers(head, writer.usedWords)
    head[#head + 1] = "return function(outer)"
    declareOuter(head, unit.highestOuter)

    -- the parameters are the first registers
    local parameters = { "r0" }
    if not takesArguments(method) then
        for i = 1, method.params do
            parameters[#parameters + 1] = "r" .. i
        end
    end
    if takesArguments(method) or takesRest(method) then
        parameters[#parameters + 1] = "..."
    end
    head[#head + 1] = "return function(" .. table.concat(parameters, ", ") .. ")"
    declareStorage(head, writer, method)
    return table.concat(head, "\n")
end

function declareHelpers(head, usedWords)
    usedWords.NULL, usedWords.NAN, usedWords.HUGE = true, true, true
    local names, sources = {}, {}
    for _, helper in ipairs(HELPERS) do
        local name, source = helper[1], helper[2]
        if usedWords[name] then
            names[#names + 1] = name
            sources[#sources + 1] = source
        end
    end
    head[#head + 1] = ("local %s = %s"):format(
        table.concat(names, ", "), table.concat(sources, ", "))
end

-- The first `count` scopes of the chain the function is made with, as locals.
function declareOuter(head, count)
    if count == 0 then
        return
    end
    local items = {}
    for i = 1, count do
        items[i] = "outer[" .. i .. "]"
    end
    head[#head + 1] = ("local %s = %s"):format(
        numberedNames("o", 1, count), table.concat(items, ", "))
end

-- Declares the places AVMWriter:register and AVMWriter:slot name.
function declareStorage(head, writer, method)
    if not writer.hasTry then
        head[#head + 1] = scratchStorage(writer)
    end

    -- the registers that are not parameters, or a table with the parameters in it
    local firstLocal = takesArguments(method) and 1 or method.params + 1
    if writer.hasRegisterTable then
        local given = {}
        for i = 0, firstLocal - 1 do
            given[i + 1] = "[" .. i .. "] = r" .. i
        end
        head[#head + 1] = ("local R = { %s }"):format(table.concat(given, ", "))
    elseif firstLocal <= writer.registerCount - 1 then
        head[#head + 1] = "local " .. numberedNames("r", firstLocal, writer.registerCount - 1)
    end

    if not writer.hasTry then
        head[#head + 1] = slotStorage(writer)
    end
end

function slotStorage(writer)
    if writer.hasSlotTable then
        return "local P = {}"
    end
    return "local " .. numberedNames("s", 1, writer.slotCount)
end

function scratchStorage(writer)
    if writer.scopeCount == 0 then
        return SCRATCH_LOCALS
    end
    return SCRATCH_LOCALS .. ", " .. numberedNames("c", 1, writer.scopeCount)
end

-- "r0, r1, r2" for "r", 0, 2.
function numberedNames(prefix, first, last)
    local names = {}
    for i = first, last do
        names[#names + 1] = prefix .. i
    end
    return table.concat(names, ", ")
end

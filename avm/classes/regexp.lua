-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- RegExp of ActionScript. AVMRegExpParser compiles the pattern to Lua functions (matchers, see
-- avm/classes/regexpmatchers.lua), once for each pattern and flags; what is here runs them.
--
-- An object keeps, besides `source` and `lastIndex`: __isRegExp, __isGlobal (the flag g), __flags
-- and __program. Not done: named groups are numbered like the others, and are not in the result.
-- Reference: https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/RegExp.html
AVMRegExp = {}

local text = AVMValues.text
local sub = string.sub
local NULL = AVMValues.NULL

local programs = {} -- "flags/source" -> { matcher, count = how many groups }

local methods, getters = {}, {}

local RegExpClass -- set at the end of the file

local init, compile, capturesOf, hasFlag

function AVMRegExp.new(source, flags)
    return AVMClass.construct(RegExpClass, source, flags)
end

-- Looks for `pattern` (a RegExp) in `value` from byte `from` on (from 0): where the match starts
-- and ends, and { count, captures... }. Nil when there is none.
function AVMRegExp.find(pattern, value, from)
    local program = pattern.__program
    local matcher, count = program.matcher, program.count
    local state = { value = value, length = #value }
    for at = from, #value do
        for i = 1, count do
            state[i] = nil
        end
        local last = AVMRegExpMatchers.run(matcher, state, at)
        if last then
            return at, last, capturesOf(state, count)
        end
    end
    return nil
end

-- What String.split does with a RegExp: the captures go in too.
function AVMRegExp.split(pattern, value, limit)
    local parts = {}
    local at = 0 -- where to look from
    local start = 0 -- where the part being read starts
    while at < #value do
        local first, last, captures = AVMRegExp.find(pattern, value, at)
        if not first or first >= #value then
            break
        end
        if last == first and first == start then
            at = at + 1 -- nothing, and right after the last cut: there is no part to cut
        else
            parts[#parts + 1] = sub(value, start + 1, first)
            for i = 1, captures.count do
                parts[#parts + 1] = captures[i] or ""
            end
            start = last
            at = last > first and last or last + 1
        end
    end
    parts[#parts + 1] = sub(value, start + 1)

    while #parts > limit do
        parts[#parts] = nil
    end
    return AVMArray.of(parts)
end

function getters.global(this)
    return this.__isGlobal
end

function getters.ignoreCase(this)
    return hasFlag(this.__flags, "i")
end

function getters.multiline(this)
    return hasFlag(this.__flags, "m")
end

-- An Array with what was found and its groups, and `index` and `input`. With the flag g, each call
-- goes on from where the last one ended, `lastIndex`.
function methods.exec(this, value)
    value = text(value)
    local from = this.__isGlobal and AVMString.byteIndex(value, this.lastIndex) or 0
    local first, last, captures = AVMRegExp.find(this, value, from)
    if not first then
        this.lastIndex = 0
        return NULL
    end
    if this.__isGlobal then
        local after = last > first and last or last + 1 -- past what is empty, not to find it again
        this.lastIndex = AVMString.characterIndex(value, after)
    end

    -- a group that took no part stays undefined
    local result = AVMArray.of({ sub(value, first + 1, last) })
    for i = 1, captures.count do
        result[i] = captures[i]
    end
    result.length = captures.count + 1
    result.index = AVMString.characterIndex(value, first)
    result.input = value
    return result
end

function methods.test(this, value)
    return this:exec(value) ~= NULL
end

function methods.toString(this)
    return "/" .. this.source .. "/" .. this.__flags
end

-- RegExp("a+", "gi"), or RegExp(another), which copies it.
function init(this, source, flags)
    if type(source) == "table" and source ~= NULL then
        source, flags = source.source, source.__flags
    end
    source = source == nil and "" or text(source)
    flags = (flags == nil or flags == NULL) and "" or text(flags)
    rawset(this, "__isRegExp", true)
    rawset(this, "__isGlobal", hasFlag(flags, "g"))
    rawset(this, "__flags", flags)
    rawset(this, "__program", compile(source, flags))
    rawset(this, "source", source)
    rawset(this, "lastIndex", 0)
end

function compile(source, flags)
    local key = flags .. "/" .. source
    if not programs[key] then
        local matcher, count = AVMRegExpParser(source, flags):parse()
        programs[key] = { matcher = matcher, count = count }
    end
    return programs[key]
end

function hasFlag(flags, flag)
    return flags:find(flag, 1, true) ~= nil
end

function capturesOf(state, count)
    local captures = { count = count }
    for i = 1, count do
        local first, last = state[i], state[-i]
        captures[i] = first and last and sub(state.value, first + 1, last) or nil
    end
    return captures
end

RegExpClass = AVMNatives.define({
    name = "RegExp",
    init = init,
    call = AVMClass.construct,
    slots = { source = { "String", "" }, lastIndex = { "int", 0 } },
    methods = methods,
    getters = getters,
})

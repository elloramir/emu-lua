-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The pieces that a pattern of RegExp is made of, when it runs. AVMRegExpParser reads the pattern
-- and puts them together.
--
-- Each piece is a matcher, a function(state, at, next). It tries to match from byte position `at`
-- (from 0). When it does, it calls `next(state, position)`, which is all that comes after it in the
-- pattern. It answers where the whole match ended, or nil. So trying another way is just this:
-- `next` answered nil, and the matcher calls it again from another position.
--
-- `state` is { value, length } of the text, with where each group starts in state[index] and where
-- it ends in state[-index].
--
-- The functions here make the matchers. Making functions inside functions is the point: the pattern
-- is compiled to closures, once, and running it reads nothing of the pattern again.
-- Reference: https://swtch.com/~rsc/regexp/regexp1.html, which also says what this way costs: with
-- a pattern like (a*)*b the time can double with each character.
AVMRegExpMatchers = {}

local byte, sub = string.byte, string.sub

local lazySet, greedySet, finish, isMatchUpTo, isInSet, characterEnd

-- Runs the matcher of a whole pattern: where the match that starts at `at` ends, or nil.
function AVMRegExpMatchers.run(matcher, state, at)
    return matcher(state, at, finish)
end

-- Nothing at all, as between the bars of (a||b).
function AVMRegExpMatchers.empty(state, at, next)
    return next(state, at)
end

-- ab: `second` goes after `first`.
function AVMRegExpMatchers.sequence(first, second)
    return function(state, at, next)
        local function goOn(_, position)
            return second(state, position, next)
        end
        return first(state, at, goOn)
    end
end

-- a|b|c: the first that lets the rest match.
function AVMRegExpMatchers.alternatives(branches)
    return function(state, at, next)
        for i = 1, #branches do
            local last = branches[i](state, at, next)
            if last then
                return last
            end
        end
        return nil
    end
end

-- (a): what is between is noted, for the result and for \1.
function AVMRegExpMatchers.capture(index, inside)
    return function(state, at, next)
        local oldFirst, oldLast = state[index], state[-index]

        -- the group ended: the rest of the pattern sees it, and it is undone if that fails
        local function close(_, position)
            local first, last = state[index], state[-index]
            state[index], state[-index] = at, position
            local result = next(state, position)
            if not result then
                state[index], state[-index] = first, last
            end
            return result
        end

        local result = inside(state, at, close)
        if not result then
            state[index], state[-index] = oldFirst, oldLast
        end
        return result
    end
end

-- (?=a) and, with `isWanted` false, (?!a): what comes next is looked at, and not taken.
function AVMRegExpMatchers.lookAhead(inside, isWanted)
    return function(state, at, next)
        local isThere = inside(state, at, finish) ~= nil
        if isThere == isWanted then
            return next(state, at)
        end
        return nil
    end
end

-- (?<=a) and (?<!a): the same for what comes before.
function AVMRegExpMatchers.lookBehind(inside, isWanted)
    return function(state, at, next)
        if isMatchUpTo(inside, state, at) == isWanted then
            return next(state, at)
        end
        return nil
    end
end

-- ^, that with the flag m is also the start of a line.
function AVMRegExpMatchers.start(isMultiline)
    return function(state, at, next)
        if at == 0 or (isMultiline and sub(state.value, at, at) == "\n") then
            return next(state, at)
        end
        return nil
    end
end

-- $, that with the flag m is also the end of a line.
function AVMRegExpMatchers.stop(isMultiline)
    return function(state, at, next)
        if at == state.length or (isMultiline and sub(state.value, at + 1, at + 1) == "\n") then
            return next(state, at)
        end
        return nil
    end
end

-- \b and, with `isWanted` false, \B. `words` is the set of the bytes that are in a word.
function AVMRegExpMatchers.wordBoundary(words, isWanted)
    return function(state, at, next)
        local isBefore = at > 0 and isInSet(words, state.value, at)
        local isAfter = at < state.length and isInSet(words, state.value, at + 1)
        if (isBefore ~= isAfter) == isWanted then
            return next(state, at)
        end
        return nil
    end
end

-- Some bytes as they are: a character that has more than one.
function AVMRegExpMatchers.literal(whole)
    return function(state, at, next)
        if sub(state.value, at + 1, at + #whole) == whole then
            return next(state, at + #whole)
        end
        return nil
    end
end

-- \1: the same text that a group has. One that matched nothing yet is empty.
function AVMRegExpMatchers.backReference(index)
    return function(state, at, next)
        local first, last = state[index], state[-index]
        local value = first and sub(state.value, first + 1, last) or ""
        if sub(state.value, at + 1, at + #value) == value then
            return next(state, at + #value)
        end
        return nil
    end
end

-- One character of a set: a table of byte -> true, by the first byte of the character.
function AVMRegExpMatchers.oneOf(set)
    return function(state, at, next)
        if at < state.length and set[byte(state.value, at + 1)] then
            return next(state, characterEnd(state.value, at))
        end
        return nil
    end
end

-- [a-z]*: characters of a set over and over. A loop, with no function for each turn.
function AVMRegExpMatchers.repeatedSet(set, least, most, isLazy)
    if isLazy then
        return lazySet(set, least, most)
    end
    return greedySet(set, least, most)
end

-- (ab)*: anything else over and over.
function AVMRegExpMatchers.repeated(matcher, least, most, isLazy)
    return function(state, start, next)
        -- goes on from `at`, after `count` turns
        local function try(at, count)
            local function again(_, position)
                -- a turn that takes nothing would go on forever
                if position == at and count >= least then
                    return nil
                end
                return try(position, count + 1)
            end
            if count < least then
                return matcher(state, at, again)
            end
            if isLazy then
                return next(state, at) or (count < most and matcher(state, at, again)) or nil
            end
            return (count < most and matcher(state, at, again)) or next(state, at)
        end
        return try(start, 0)
    end
end

-- Takes one more character each time that the rest does not match.
function lazySet(set, least, most)
    return function(state, at, next)
        local value, length = state.value, state.length
        local count = 0
        while true do
            local last = count >= least and next(state, at)
            if last then
                return last
            end
            if count >= most or at >= length or not set[byte(value, at + 1)] then
                return nil
            end
            at = characterEnd(value, at)
            count = count + 1
        end
    end
end

function greedySet(set, least, most)
    return function(state, at, next)
        -- take all there are, noting where each one ends
        local value, length = state.value, state.length
        local ends, count = { [0] = at }, 0
        while count < most and at < length and set[byte(value, at + 1)] do
            at = characterEnd(value, at)
            count = count + 1
            ends[count] = at
        end

        -- and give them back one by one until the rest matches
        for i = count, least, -1 do
            local last = next(state, ends[i])
            if last then
                return last
            end
        end
        return nil
    end
end

-- The `next` of the end of a pattern.
function finish(_, at)
    return at
end

-- Whether `inside` matches some text that ends exactly at `at`.
function isMatchUpTo(inside, state, at)
    local function endsHere(_, position)
        if position == at then
            return position
        end
        return nil
    end
    for start = at, 0, -1 do
        if inside(state, start, endsHere) then
            return true
        end
    end
    return false
end

function isInSet(set, value, index)
    return set[byte(value, index)] == true
end

-- The position after the character at `at`: with it go the bytes 10xxxxxx of UTF-8 that follow.
function characterEnd(value, at)
    at = at + 1
    if byte(value, at) >= 0xc0 then
        while bit.band(byte(value, at + 1) or 0, 0xc0) == 0x80 do
            at = at + 1
        end
    end
    return at
end

-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The method being compiled, as the files of avm/emit/ see it: where it is from, the scope chain at
-- the instruction being written, and the lists that the compiled code reads from when it runs
-- (`unit` in that code is this same object, see avm/runtime.lua).
AVMUnit = Object:extend()

-- The arguments are those of AVMCompiler.compile; `decoded` is what AVMDecoder.decode gave.
function AVMUnit:new(domain, data, method, owner, outer, decoded)
    self.domain, self.data, self.method = domain, data, method
    self.owner = owner -- traits of the class it is in, nil for a closure
    self.thisNote = owner and { traits = owner } or nil
    self.decoded = decoded

    -- the scope chain: the objects the method was made with, and the scopes it pushed where the
    -- code is now, { expression, note, isWith }
    self.outer = outer
    self.highestOuter = 0 -- the last of `outer` that its code names
    self.scopes = {}
    self.depth = 0

    -- the definitions of the domain it names, and what it finds of each when it runs
    self.globals = {} -- list of multinames
    self.placeOf = {} -- multiname -> its place in the list
    self.values = {} -- C in the code
    self.holders = {} -- H in the code

    self.activationTraits = nil
    self.caught = {} -- number of a handler -> traits of the object with its variable
end

-- Lets go of what only the compiler reads: the unit stays for as long as its code. Of what was
-- decoded, AVMRuntime.handlerOf still asks for the handlers.
function AVMUnit:forgetSource()
    self.decoded = { handlers = self.decoded.handlers }
    self.scopes, self.placeOf, self.thisNote, self.method = nil, nil, nil, nil
end

function AVMUnit:multiname(index)
    return self.data.pool.multinames[index]
end

-- The place of a definition in C and H.
function AVMUnit:indexOf(multiname)
    local index = self.placeOf[multiname]
    if not index then
        index = #self.globals + 1
        self.globals[index] = multiname
        self.placeOf[multiname] = index
    end
    return index
end

-- The code for scope `i` of the chain the method was made with.
function AVMUnit:outerName(i)
    self.highestOuter = math.max(self.highestOuter, i)
    return "o" .. i
end

-- The code of the whole chain, for the functions and classes made at this point: "{ o1, r0, c2 }".
function AVMUnit:scopeList()
    local names = {}
    for i = 1, #self.outer do
        names[i] = self:outerName(i)
    end
    for depth = 1, self.depth do
        names[#names + 1] = self.scopes[depth].expression
    end
    return "{ " .. table.concat(names, ", ") .. " }"
end

-- The traits of the object with the variables that the method shares with its closures.
function AVMUnit:activation()
    if not self.activationTraits then
        self.activationTraits =
            AVMClass.fromTraits("activation", self.method.body.traits, self.domain, self.data, {})
    end
    return self.activationTraits
end

-- The traits of the object with the variable that handler `index` catches in.
function AVMUnit:catchTraits(index)
    if not self.caught[index] then
        local caughtName = self.decoded.handlers[index].name
        local variable = { name = caughtName and caughtName.name or "e", kind = "slot", slot = 1 }
        self.caught[index] = AVMClass.fromTraits("catch", { variable }, self.domain, self.data, {})
    end
    return self.caught[index]
end

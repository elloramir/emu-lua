-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- A SWF put to run: its File, the domain its classes are in, and which class each of its characters
-- has. The same file can run in many domains, but one that is loaded again and again on its own
-- (the sword of every other player) shares its first Movie: compiling its classes once is enough.
Movie = Object:extend()

local rawget = rawget

-- parent domain -> file -> the Movie that ran alone under it. The Movies are weak too: one is
-- shared while something of it is there, or while MovieLoader keeps it. A Movie refers to its file
-- and to the parent domain, and LuaJIT keeps the value of a weak key even when only the value
-- refers to the key: strong, no file would ever go away.
local alone = setmetatable({}, { __mode = "k" })

local remember, addBytecode

function Movie:new(file, domain)
    self.file = file
    self.domain = domain
    self.classes = {} -- character id -> its class object, false for none
end

-- Runs `file` in `domain`, in a job: reading a big one takes some frames. Answers the Movie. When
-- the domain is new and has nothing in it, the one of an earlier load can be taken: the caller has
-- to use the domain of the Movie from then on.
function Movie.load(file, domain)
    local isAlone = domain.parent and next(domain.scripts) == nil and next(domain.symbols) == nil
    local known = isAlone and alone[domain.parent]
    if known and known[file] then
        return known[file]
    end

    -- this domain is getting a second file, so its first Movie can no longer be shared
    local first = domain.aloneFile
    if first then
        alone[domain.parent][first] = nil
        domain.aloneFile = nil
    end

    local movie = Movie(file, domain)
    addBytecode(movie)
    -- a name in the domain is of the first file that has it
    for name, id in pairs(file.symbols) do
        if not domain.symbols[name] then
            domain.symbols[name] = { movie = movie, id = id }
        end
    end

    if isAlone then
        remember(movie)
    end
    return movie
end

-- The width and the height, in pixels. The box of a file does not have to start at 0, 0.
function Movie:size()
    local bounds = self.file.bounds
    return bounds[3] - bounds[1], bounds[4] - bounds[2]
end

-- The class linked to character `id`, nil when it has none. The one that is missing is not looked
-- for again.
function Movie:classOf(id)
    local class = self.classes[id]
    if class == nil then
        local name = self.file.classNames[id]
        class = name and self.domain:named(name)
        if type(class) ~= "table" or not AVMClass.traitsOf(class) then
            class = false
        end
        self.classes[id] = class
    end
    return class or nil
end

-- The character that objects of `traits` show: { movie, id }, of the class or of one above it.
function Movie.symbolOf(traits)
    while traits do
        -- kept on the class: false for none
        local symbol = rawget(traits, "symbol")
        if symbol == nil then
            local domain = traits.domain
            local name = traits.uri == "" and traits.name or traits.uri .. "." .. traits.name
            symbol = domain and domain.symbols[name] or false
            traits.symbol = symbol
        end
        if symbol then
            return symbol
        end
        traits = traits.super
    end
    return nil
end

-- Keeps a movie that is alone in its domain, for the next load of its file.
function remember(movie)
    local domain, file = movie.domain, movie.file
    local known = alone[domain.parent]
    if not known then
        known = setmetatable({}, { __mode = "kv" })
        alone[domain.parent] = known
    end
    known[file] = movie
    domain.aloneFile = file
end

-- Adds the classes of the file to the domain, and starts the last script of the last tag: the
-- others start when something asks for them.
function addBytecode(movie)
    local file, last = movie.file, nil
    for _, tag in ipairs(file.abcTags) do
        local from, stop = tag.pos, tag.pos + tag.len - 1
        if tag.named then
            from = file.body:find("\0", from + 4, true) + 1 -- flags, then a name
        end
        last = Abc.read(file.body:sub(from, stop))
        movie.domain:add(last)
        Jobs.pause()
    end
    if last then
        AVMRuntime.run(movie.domain.start, movie.domain, last)
    end
end

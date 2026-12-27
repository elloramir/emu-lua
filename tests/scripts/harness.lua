-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The plugin that tests/scripts/generate.py puts in a player.
--
-- It lets the movie start, then runs it many times faster while it clicks the
-- nodes of the scene and presses keys, and keeps a picture of where it ended.
--
-- A movie that is stuck shows nothing new however much it is clicked, so the
-- symbols that first showed after the warmup are counted.
--
-- What the player did wrong goes to the file of TEST_OUT. The file is written
-- as the run goes, so that a crash does not lose it. TEST_SECONDS is how long
-- the run lasts.

local OUT     = os.getenv("TEST_OUT")
local SECONDS = tonumber(os.getenv("TEST_SECONDS"))

-- in the save directory
local SHOT = "shot.png"

-- seconds
local WARMUP      = 3
local TICK_BUDGET = 0.05
local SAVE_PERIOD = 1

local TICKS_PER_LOOK = 100

local TICKS_PER_CLICK = 2
local TICKS_PER_NOISE = 10
local MAX_NODES       = 400
local MAX_TEXT        = 600

local KEYS = {
    "space", "return", "escape",
    "left", "right", "up", "down",
    "w", "a", "s", "d",
    "z", "x", "p",
    "1", "2",
}

local PLAYER_FOLDERS = {
    "avm/",
    "flash/",
    "player/",
    "render/",
    "swf/",
    "math/",
    "libs/",
    "jobs/",
}

local realTime      = love.timer.getTime
local quit          = love.event.quit
local reportFailure = Report.failure
local reportMissing = Report.missing

-- what tests/scripts/generate.py reads
local result = {
    started = false,
    done    = false,

    frames = 0,
    clicks = 0,
    speed  = 0,

    newSymbols = 0,

    -- the error the movie threw the most times
    thrown      = "",
    thrownCount = 0,

    errors  = {},
    missing = {},
    crashes = {},
}

-- list of the result -> text -> true
local seen = {
    errors  = {},
    missing = {},
    crashes = {},
}

local stage = nil

-- symbol -> true, the ones that were on the stage
local shown = {}

-- error the movie threw -> times
local throws = {}

-- nodes of the last walk that were not clicked yet
local queue = {}

local startTime = realTime()
local saveTime  = 0

-- what the movie sees as the time, once it runs fast
local virtualTime = 0
local fastSince   = 0

local isFast   = false
local isEnding = false

local onMovie, onUpdate
local onFailure, onMissing, onCrash
local ignore, accept

local save, note, isOfPlayer
local startFast, finish, keepPicture, fakeTime
local look, lookAt, countThrow
local runFast, tick, guard, describe
local clickNext, nextTarget, collect, centerOf
local click, clickAnywhere, pressKey

function onMovie(object)
    stage = Script.node(object).parent
    startTime = realTime()
    result.started = true

    -- the same clicks in every run
    math.randomseed(1)
    save()
end

function onUpdate()
    local elapsed = realTime() - startTime

    if isEnding then
        return
    end

    if elapsed > SECONDS then
        finish()
        return
    end

    if not stage then
        return
    end

    if isFast then
        local fast = math.max(0.001, elapsed - WARMUP)
        runFast()
        result.speed = (virtualTime - fastSince) / fast
    elseif elapsed > WARMUP then
        startFast()
    end

    if elapsed - saveTime > SAVE_PERIOD then
        saveTime = elapsed
        save()
    end
end

-- Keeps only what is of the player: an error that the movie throws by itself
-- is its own.
function onFailure(problem)
    local trace = problem.trace or ""
    local isText, message = pcall(AVMValues.text, problem.value)

    if not isText then
        message = tostring(problem.value)
    end

    if isOfPlayer(trace) then
        note("errors", trace:match("[^\n]+"))
    elseif message:find("^VerifyError") then
        note("errors", message)
    else
        countThrow(message)
    end

    return reportFailure(problem)
end

function onMissing(what)
    note("missing", what)
    return reportMissing(what)
end

function onCrash(problem)
    note("crashes", problem)
end

-- In place of what would let a movie reach out of the test.
function ignore()
end

function accept()
    return true
end

function save()
    local file = io.open(OUT, "w")
    if not file then
        return
    end

    file:write(Json.encode(result))
    file:close()
end

function note(list, text)
    text = tostring(text):sub(1, MAX_TEXT)
    if seen[list][text] then
        return
    end

    seen[list][text] = true
    table.insert(result[list], text)
    save()
end

-- Whether a message of Lua is of a file of the player, and not of the code made
-- from the movie.
function isOfPlayer(message)
    local path = message:match("^%.?/?([%w_/]+%.lua):%d+:")
    if not path then
        return false
    end

    for _, folder in ipairs(PLAYER_FOLDERS) do
        if path:sub(1, #folder) == folder then
            return true
        end
    end

    return false
end

function countThrow(message)
    local times = (throws[message] or 0) + 1
    throws[message] = times

    if times > result.thrownCount then
        result.thrown = message:sub(1, MAX_TEXT)
        result.thrownCount = times
    end
end

-- From here on, the timers and getTimer of the movie see the time of the frames
-- that ran.
function startFast()
    look(stage, false)

    isFast = true
    virtualTime = realTime()
    fastSince = virtualTime
    love.timer.getTime = fakeTime
end

function finish()
    isEnding = true

    if stage then
        look(stage, true)
        love.graphics.captureScreenshot(keepPicture)
    else
        quit()
    end
end

function keepPicture(image)
    image:encode("png", SHOT)

    result.done = true
    save()
    quit()
end

-- Marks the symbols under `node` as shown. With `isNew`, the ones that were not
-- yet are counted.
function look(node, isNew)
    for _, child in ipairs(node.children or {}) do
        lookAt(child, isNew)
        look(child, isNew)
    end
end

function lookAt(node, isNew)
    local symbol = node.id
    if not symbol or shown[symbol] then
        return
    end

    shown[symbol] = true
    if isNew then
        result.newSymbols = result.newSymbols + 1
    end
end

function fakeTime()
    return virtualTime
end

function runFast()
    local start = realTime()

    repeat
        guard(tick)

        if result.frames % TICKS_PER_LOOK == 0 then
            look(stage, true)
        end

        if result.frames % TICKS_PER_CLICK == 0 then
            guard(clickNext)
        end

        if result.frames % TICKS_PER_NOISE == 0 then
            guard(clickAnywhere)
            guard(pressKey)
        end
    until realTime() - start > TICK_BUDGET
end

function tick()
    local length = 1 / stage.frameRate
    virtualTime = virtualTime + length

    Clock.update()
    Input.update(length)
    Player.tick()

    result.frames = result.frames + 1
end

-- Calls fn. An error that gets out of it would have ended the player.
function guard(fn)
    local ok, problem = xpcall(fn, describe)
    if not ok and problem then
        note("crashes", problem)
    end
end

-- Nil for what a script threw, which is not a problem of the player.
function describe(problem)
    if getmetatable(problem) == AVMRuntime.THROWN then
        return nil
    end

    local trace = debug.traceback("", 2):gsub("%s+", " ")
    return tostring(problem) .. " | " .. trace
end

function clickNext()
    local x, y = nextTarget()
    if x then
        click(x, y)
    end
end

-- The middle of the next node that is on the stage, nil when there is none.
-- When a walk of the scene is over, another one starts.
function nextTarget()
    if #queue == 0 then
        collect(stage)
    end

    while #queue > 0 do
        local x, y = centerOf(table.remove(queue))
        if x then
            return x, y
        end
    end
end

function collect(node)
    for _, child in ipairs(node.children or {}) do
        if #queue >= MAX_NODES then
            return
        end

        if child.visible ~= false then
            table.insert(queue, child)
            collect(child)
        end
    end
end

function centerOf(node)
    if not node.parent or not node:isOnStage() then
        return nil
    end

    local left, top, right, bottom = node:boundsIn(nil)
    if not left then
        return nil
    end

    local x = (left + right) / 2
    local y = (top + bottom) / 2
    local isInside = x >= 0 and y >= 0
        and x <= stage.stageWidth
        and y <= stage.stageHeight

    if not isInside then
        return nil
    end

    return x, y
end

-- At a point of the stage, through the input of the player, as a mouse does.
function click(x, y)
    local scale, left, top = stage:fit()
    local windowX = left + x * scale
    local windowY = top + y * scale

    Input.mouseMoved(stage, windowX, windowY)
    Input.mousePressed(stage, windowX, windowY)
    Input.mouseReleased(stage, windowX, windowY, 1)

    result.clicks = result.clicks + 1
end

function clickAnywhere()
    local x = math.random() * stage.stageWidth
    local y = math.random() * stage.stageHeight
    click(x, y)
end

function pressKey()
    local key = KEYS[math.random(#KEYS)]
    Input.key(stage, "keyDown", key)
    Input.key(stage, "keyUp", key)
end

Report.failure = onFailure
Report.missing = onMissing

love.errorhandler            = onCrash
love.event.quit              = ignore
love.system.openURL          = accept
love.system.setClipboardText = ignore
love.window.setFullscreen    = accept

plugin:on("movie", onMovie)
plugin:on("update", onUpdate)

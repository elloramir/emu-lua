-- Copyright 2026 Elloramir.
-- All rights reserved.

-- The clock of the player: what a frame of the stage does, and in which order.
--   enter      every clip that plays goes one frame on, the deepest first, and `enterFrame`
--   construct  the objects of what the timelines placed are made, and `frameConstructed`
--   scripts    the script of each frame that was entered
--   exit       `exitFrame`, and what was left for the end of the frame
-- A script that sends a clip to another frame has the last three run again on the spot.
-- A file for Flash Player 9 or before is another matter: there the clip stays in its new frame for
-- a tick, and the script of that frame runs with those of everybody.
-- What no longer has a parent, or never had one, plays as well while something refers to it.
-- Reference: run_all_phases_avm2 and run_inner_goto_frame of
-- https://github.com/ruffle-rs/ruffle/blob/master/core/src/frame_lifecycle.rs
--
-- The walks only go where something is to be done: see the marks of
-- flash/display/displayobject.lua.
Player = {}

local MAX_TICKS = 3 -- frames made in one update at the most: a slow machine plays slower
local MAX_NESTING = 64 -- a goto in the script of a goto in...
local LAST_WITHOUT_NESTING = 9 -- version of the files whose gotos do not run the frame on the spot

Player.stage = nil
Player.domain = nil -- the domain of the root movie
Player.systemDomain = nil -- the one above it, with nothing but the classes of the player
Player.lateness = 0 -- how far the time is into the next frame, from 0 to 1
Player.isRendering = false -- a script asked for the `render` event

local orphans = setmetatable({}, { __mode = "k" }) -- nodes without a parent
local fresh = {} -- the ones made since the last tick: they wait for one before they play
local later = {} -- { fn, context }: what waits for the end of the frame
local again = {} -- clips of old files that their own script sent to a frame with another script
local timeLeft = 0 -- seconds that are owed to the clips
local nesting = 0 -- frames run on the spot, one inside the other

local settleFrame, everyRoot, enter, skipEnter, runScripts, runScript, runAgain, isOld
local runLater

function Player.start(stage)
    Player.stage = stage
end

-- Makes the frames that are due. `dt` is in seconds.
function Player.update(dt)
    Clock.update()
    local length = 1 / Player.stage.frameRate -- seconds of a frame
    timeLeft = timeLeft + dt
    local count, began = 0, love.timer.getTime()
    while timeLeft >= length do
        -- catching up must not make the next frame later still: what is owed is forgotten
        if count > 0 and love.timer.getTime() - began >= length then
            timeLeft = timeLeft % length
            break
        end
        timeLeft = timeLeft - length
        count = count + 1
        if count > MAX_TICKS then
            timeLeft = 0
            break
        end
        Player.tick()
    end
    Player.lateness = math.min(1, timeLeft / length)
end

-- One frame, whatever the time.
function Player.tick()
    DisplayObject.nextTick()

    everyRoot(enter)
    -- what was made since the last tick stood still in this one, and plays from the next on
    for i = #fresh, 1, -1 do
        fresh[i].skipsFrame = false
        fresh[i] = nil
    end
    Events.broadcast("enterFrame")

    settleFrame()
    runLater()
    if Player.isRendering then
        Player.isRendering = false
        Events.broadcast("render")
    end
    DisplayObject.settle()
end

-- Calls fn(context) at the end of the frame, or of the next one.
function Player.later(fn, context)
    later[#later + 1] = { fn, context }
end

-- Puts `content`, the node of a file that was just loaded, in `parent`, and runs its first frame
-- without waiting for the next one.
function Player.show(content, parent)
    parent:insert(content, 0)
    Script.of(parent) -- the stage has no object until its first movie comes
    if content.start then
        content:start()
    end
    if content.class then
        content:markUp("hasNew")
    end
    settleFrame()
end

-- `node` has no parent: it still plays.
function Player.adopt(node)
    orphans[node] = true
    node.skipsFrame = true
    fresh[#fresh + 1] = node
end

-- `node` got a parent, which plays it from now on.
function Player.unadopt(node)
    orphans[node] = nil
end

-- `node` lost its parent.
function Player.release(node)
    orphans[node] = true
end

-- Makes the objects that are missing in `node` and under it.
function Player.construct(node)
    if not node.hasNew then
        return
    end
    node.hasNew = nil
    if node.class and not node.script then
        Script.of(node)
    end
    local children = node.children
    if children then
        for i = 1, #children do
            Player.construct(children[i])
        end
    end
end

-- Sends a clip to frame number `frame`. From its own script it waits for it to end.
function Player.goTo(clip, frame, plays)
    if clip.isRunning and not (isOld(clip) and frame == clip.frame) then
        clip.queuedGoto = { frame = frame, plays = plays }
        return
    end

    clip:setPlaying(plays)
    clip.skipsFrame = false
    if math.max(1, math.min(frame, clip.count)) ~= clip.frame then
        clip:show(frame)
    end

    -- an old one stands in the new frame for a tick
    if isOld(clip) then
        clip.skipsFrame = true
        clip:markUp("hasClips") -- for the next tick to get to it
        return
    end

    -- the others have it run now
    if nesting < MAX_NESTING then
        nesting = nesting + 1
        settleFrame()
        nesting = nesting - 1
    end
end

-- The last three phases.
function settleFrame()
    everyRoot(Player.construct)
    Events.broadcast("frameConstructed")
    everyRoot(runScripts)
    runAgain()
    Events.broadcast("exitFrame")
end

-- Calls visit(node) for the orphans with something to do, and then for the stage. The orphans can
-- change on the way: they are listed first.
function everyRoot(visit)
    local list = nil
    for node in pairs(orphans) do
        if node.hasClips or node.hasNew or node.hasScripts then
            list = list or {}
            list[#list + 1] = node
        end
    end
    if list then
        for i = 1, #list do
            visit(list[i])
        end
    end
    visit(Player.stage)
end

-- One frame on for the clips in `node`, and then for itself.
function enter(node)
    if not node.hasClips then
        return
    end
    if node.skipsFrame then
        skipEnter(node)
        return
    end
    node.hasClips = nil

    -- the ones on top first
    local children = node.children
    for i = #children, 1, -1 do
        enter(children[i])
    end
    if node.kind == "clip" and node.playing and node.count > 1 then
        node.hasClips = true
        node:advance()
    end

    -- the mark stays while something still plays under it, in the children of the new frame
    children = node.children
    for i = 1, #children do
        if children[i].hasClips then
            node.hasClips = true
            break
        end
    end
end

-- `node` stands still in this tick, and so does all that is under it.
function skipEnter(node)
    node.skipsFrame = false
    local children = node.children
    for i = #children, 1, -1 do
        if children[i].hasClips then
            children[i].skipsFrame = true
            enter(children[i])
        end
    end
end

-- The scripts of the frames that were entered in `node` and under it.
function runScripts(node)
    if not node.hasScripts then
        return
    end
    node.hasScripts = nil
    if node.isScriptDone == false and not node.isRunning then
        runScript(node)
    end
    local children = node.children
    for i = 1, #children do
        runScripts(children[i])
    end
end

-- The script of the frame `clip` is in.
function runScript(clip)
    clip.isScriptDone = true
    local fn = clip.frameScripts and clip.frameScripts[clip.frame]
    if not fn then
        return
    end
    clip.isRunning = true
    AVMRuntime.run(fn.__fn, fn.__this or clip.script)
    clip.isRunning = false

    -- the script sent its own clip to another frame
    local jump = clip.queuedGoto
    if not jump then
        return
    end
    clip.queuedGoto = nil
    Player.goTo(clip, jump.frame, jump.plays)
    if isOld(clip) then
        Player.construct(clip)
        again[#again + 1] = clip
    end
end

-- The scripts of the frames that old clips sent themselves to. Those can do the same: what is left
-- in `again` goes to the end of the list.
function runAgain()
    local list, i = again, 1
    again = {}
    while list[i] and i <= MAX_NESTING do
        local clip = list[i]
        if clip.isScriptDone == false and not clip.isRunning then
            runScript(clip)
        end
        for _, other in ipairs(again) do
            list[#list + 1] = other
        end
        again = {}
        i = i + 1
    end
end

-- Whether a clip is of a file for Flash Player 9 or before.
function isOld(clip)
    return clip.movie ~= nil and clip.movie.file.version <= LAST_WITHOUT_NESTING
end

-- What one of them leaves for later is for the end of the next frame.
function runLater()
    local list = later
    later = {}
    for _, item in ipairs(list) do
        item[1](item[2])
    end
end

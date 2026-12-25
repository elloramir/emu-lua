-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- How long a frame can take with what the last tick changed. All of it at once makes one long frame
-- in every tick, that is seen as a stutter; there are some frames until the next tick, and each
-- does a part. When a tick brings more than what fits until the next one, what is drawn stays some
-- ticks behind, and the frames are as short as before. It goes in rounds, so everything has its
-- turn: what changes again after it was made waits for the end of the round.
WorkBudget = Object:extend()

-- Seconds of a frame for the work and for drawing what is ready. With what else there is in one
-- (the scripts, the window) it makes a bit more than 100 in a second.
local FRAME = 0.006
local LEAST, MOST = 0.0015, 0.008 -- seconds of a frame that are always, and at most, for the work

local LONG_ROUND = 3 -- ticks: one that takes more gets all the time there can be

local clock = love.timer.getTime

function WorkBudget:new()
    self.tick = 0
    self.round = 0 -- the tick this round started in: what waits since then or before is in it
    self.left = math.huge -- seconds
    self.drawing = 0 -- seconds that drawing what is ready took in the last frame
    self.isRunning = false -- out of a frame everything is made at once
    self.isBehind = false -- something was left for the next frame
    self.isRoundLeft = false -- and it is of this round
    self.whole = 0 -- pictures being made, one in the other: see beginWhole
    self.startedAt = nil
end

function WorkBudget:setTick(tick)
    self.tick = tick
end

function WorkBudget:start()
    if not self.isRoundLeft then
        self.round = self.tick
    end
    self.isRunning = Settings.spreadsWork
    self.isBehind, self.isRoundLeft = false, false
    self.left = math.min(MOST, math.max(LEAST, FRAME - self.drawing))
    if self.tick - self.round > LONG_ROUND then
        self.left = MOST
    end
end

function WorkBudget:stop()
    self.isRunning = false
end

-- Asks to leave something for the next frame. `since` is what this answered the last time: the tick
-- it waits from, or nil when it has to be done now.
function WorkBudget:postpone(since)
    if not self.isRunning or self.whole > 0 then
        return nil
    end
    since = since or self.tick
    local isOfRound = since <= self.round
    if isOfRound and self.left > 0 then
        return nil
    end
    self.isBehind = true
    self.isRoundLeft = self.isRoundLeft or isOfRound
    return since
end

-- What is made between these two is made whole: nothing in it is left for later.
function WorkBudget:beginWhole()
    self.whole = self.whole + 1
end

function WorkBudget:endWhole()
    self.whole = self.whole - 1
end

function WorkBudget:beginWork()
    self.startedAt = clock()
end

function WorkBudget:endWork()
    self.left = self.left - (clock() - self.startedAt)
end

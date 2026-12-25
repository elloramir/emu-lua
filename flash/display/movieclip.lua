-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.MovieClip: what plays a timeline. First the node, which keeps the children that a
-- Timeline (swf/timeline.lua) places, and then what a script does with it. What happens in a frame,
-- and in which order, is in player/player.lua. Frames count from 1.
--
-- A child stays the same object for as long as the placement it came from lasts, whichever way the
-- playhead moves: `born` is the frame that placed it, and tells one from the next at its depth.
-- References: chapters 3 and 13 of https://open-flash.github.io/mirrors/swf-spec-19.pdf,
-- https://github.com/ruffle-rs/ruffle/blob/master/core/src/display_object/movie_clip.rs and
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/MovieClip.html
MovieClip = DisplayObjectContainer:extend()

MovieClip.kind = "clip"

local rawget = rawget

local NULL = AVMValues.NULL

local MAX_NESTING = 24 -- a sprite can place itself: stop somewhere

local display = AVMNatives.package("flash.display")

-- Fields that are not in the constructor:
--   frameScripts   frame number -> Function of the script. See addFrameScript
--   detached       depth -> `born` of the placement whose child a script took out
--   queuedGoto     { frame, plays } asked for by its own frame script, for when it ends
--   isRunning      its frame script is running
--   isDisabled, trackAsMenu   what a script said of it as a button: only kept

local removeOld, childrenNotIn, isAbove, takeOut, placeNew, createChild, looksSame, nestingOf

function MovieClip:new(movie, timeline, id)
    MovieClip.super.new(self, movie, id)
    self.timeline = timeline -- nil for one that a script made with nothing in it
    self.scale9Grid = id and movie and movie.file.grids[id]
    self.frame = 1
    self.count = timeline and #timeline.frames or 1
    self.playing = true
    self.isScriptDone = true -- the script of the current frame ran
    if self.count > 1 then
        self.hasClips = true
    end
end

-- Places the children of the first frame. Apart from the constructor: they are made after it is in
-- its parent.
function MovieClip:start()
    if self.timeline then
        placeNew(self, self.timeline:displayList(1))
        self:enteredFrame()
    end
end

function MovieClip:setPlaying(playing)
    self.playing = playing
    if playing and self.count > 1 then
        self:markUp("hasClips")
    end
end

-- One frame on, back to the first after the last.
function MovieClip:advance()
    if self.count <= 1 then
        return
    end
    self:show(self.frame < self.count and self.frame + 1 or 1)
end

-- Goes to a frame: takes out what is not in it, and then places what is.
function MovieClip:show(frame)
    frame = math.max(1, math.min(frame, self.count))
    if frame <= self.frame then
        self.detached = nil -- played again from the start, the timeline places everything again
    end
    local list = self.timeline and self.timeline:displayList(frame) or {}
    removeOld(self, list)
    self.frame = frame
    placeNew(self, list)
    self:enteredFrame()
end

-- The script of the frame it is in now, if there is one, has to run.
function MovieClip:enteredFrame()
    if self.frameScripts and self.frameScripts[self.frame] then
        self.isScriptDone = false
        self:markUp("hasScripts")
    else
        self.isScriptDone = true
    end
end

-- Label or number -> frame number, nil for a label it does not have.
function MovieClip:frameOf(target)
    if type(target) ~= "string" then
        return target
    end
    local frame = self.timeline and self.timeline.labels[target]
    return frame or tonumber(target)
end

-- The last label up to the current frame and its frame; nil before the first.
function MovieClip:currentLabel()
    local closest, closestFrame = nil, 0
    for label, frame in pairs(self.timeline and self.timeline.labels or {}) do
        if frame <= self.frame and frame > closestFrame then
            closest, closestFrame = label, frame
        end
    end
    return closest, closestFrame
end

function MovieClip:remove(child)
    -- a script took out what the timeline still places
    if child.born and self.byDepth[child.depth] == child and child.placement then
        self.detached = self.detached or {}
        self.detached[child.depth] = child.born
    end
    MovieClip.super.remove(self, child)
end

-- Copies what the timeline says of a child. What a script moved stays where the script put it.
function MovieClip.applyPlacement(child, placement)
    local old = child.placement
    child.placement = placement
    if child.isMoved then
        return
    end
    if placement.matrix and (not old or old.matrix ~= placement.matrix) then
        child:setMatrix(placement.matrix)
    end

    if old and looksSame(old, placement) then
        return
    end
    child.colorTransform = placement.colorTransform
    child.blend = placement.blend
    child.filters = FilterPass.ofFile(placement.filters)
    if old == nil or old.visible ~= placement.visible then
        child.visible = placement.visible ~= false -- nil when the file does not say
    end
    if child.setRatio and placement.ratio ~= (old and old.ratio) then
        child:setRatio(placement.ratio)
    end
    child:redrawParent()
end

-- Takes out the children whose placement is not in `list`, from the top down.
function removeOld(clip, list)
    if next(clip.byDepth) == nil then
        return
    end
    local gone = childrenNotIn(clip, list)
    if not gone then
        return
    end
    table.sort(gone, isAbove)
    for _, child in ipairs(gone) do
        -- the script of one that left before can have taken it out
        if clip.byDepth[child.depth] == child then
            takeOut(clip, child)
        end
    end
end

-- The children the timeline placed that are not of a placement of `list`, nil for none.
function childrenNotIn(clip, list)
    local wanted = {} -- depth -> placement
    for i = 1, #list do
        wanted[list[i].depth] = list[i]
    end

    local gone = nil
    for depth, child in pairs(clip.byDepth) do
        local placement = wanted[depth]
        if not placement or placement.born ~= child.born then
            gone = gone or {}
            gone[#gone + 1] = child
        end
    end
    return gone
end

function isAbove(child, other)
    return child.depth > other.depth
end

function takeOut(clip, child)
    clip.byDepth[child.depth] = nil
    -- one that a script put somewhere else in the list stays there, on its own
    if child.isOfScript then
        return
    end
    Script.onRemoved(child)
    DisplayObjectContainer.remove(clip, child)
    Script.clearField(clip, child)
end

-- Places or updates the child of each placement. One that a script took out does not come back.
function placeNew(clip, list)
    local byDepth, detached = clip.byDepth, clip.detached
    for i = 1, #list do
        local placement = list[i]
        local child = byDepth[placement.depth]
        local isTakenOut = detached and detached[placement.depth] == placement.born
        if not child and not isTakenOut then
            createChild(clip, placement)
        elseif child and child.placement ~= placement then
            MovieClip.applyPlacement(child, placement)
        end
    end
end

function createChild(clip, placement)
    local child = Symbol.instantiate(clip.movie, placement.id, placement.ratio)
    if not child or (child.kind == "clip" and nestingOf(clip) > MAX_NESTING) then
        return
    end
    child.name = placement.name
    child.clipDepth = placement.clipDepth
    child.born = placement.born
    MovieClip.applyPlacement(child, placement)
    clip:insertAtDepth(child, placement.depth)
    if child.start then
        child:start()
    end
    Script.onPlaced(clip, child)
end

-- Whether two placements differ in the matrix at the most.
function looksSame(old, placement)
    return old.colorTransform == placement.colorTransform
        and old.blend == placement.blend and old.filters == placement.filters
        and (old.visible ~= false) == (placement.visible ~= false)
        and old.ratio == placement.ratio
end

-- How many nodes there are from here to the top of the tree.
function nestingOf(node)
    local depth = 0
    while node do
        depth = depth + 1
        node = node.parent
    end
    return depth
end

-- What the scripts see. The node is not always a clip: a class that extends MovieClip can be linked
-- to something without a timeline, which is then one frame that stands still.

local methods, getters, setters = {}, {}, {}

local newNode, goTo, setFrameScript, labelsOf, sceneOf, isBefore

function getters.currentFrame(this)
    return rawget(this, "__node").frame or 1
end

function getters.totalFrames(this)
    return rawget(this, "__node").count or 1
end

-- A file only plays when all of it is here.
getters.framesLoaded = getters.totalFrames

function getters.isPlaying(this)
    return rawget(this, "__node").playing or false
end

-- The last label up to the current frame. currentFrameLabel is only the one of that very frame.
function getters.currentLabel(this)
    return rawget(this, "__node"):currentLabel() or NULL
end

function getters.currentFrameLabel(this)
    local node = rawget(this, "__node")
    local label, frame = node:currentLabel()
    return frame == node.frame and label or NULL
end

function getters.currentLabels(this)
    return labelsOf(rawget(this, "__node"))
end

function getters.currentScene(this)
    return sceneOf(rawget(this, "__node"))
end

function getters.scenes(this)
    return AVMArray.of({ sceneOf(rawget(this, "__node")) }, 1)
end

-- Only kept: a clip that is not enabled still takes the mouse.
function getters.enabled(this)
    return rawget(this, "__node").isDisabled ~= true
end

function setters.enabled(this, value)
    rawget(this, "__node").isDisabled = not AVMValues.truthy(value)
end

-- Only kept: the button that was pressed does not hand over to the one the mouse is let go on.
function getters.trackAsMenu(this)
    return rawget(this, "__node").trackAsMenu or false
end

function setters.trackAsMenu(this, value)
    rawget(this, "__node").trackAsMenu = value
end

function methods.play(this)
    local node = rawget(this, "__node")
    if node.setPlaying then
        node:setPlaying(true)
    end
end

function methods.stop(this)
    local node = rawget(this, "__node")
    if node.setPlaying then
        node:setPlaying(false)
    end
end

function methods.gotoAndPlay(this, frame)
    goTo(this, frame, true)
end

function methods.gotoAndStop(this, frame)
    goTo(this, frame, false)
end

function methods.nextFrame(this)
    local node = rawget(this, "__node")
    Player.goTo(node, node.frame + 1, false)
end

function methods.prevFrame(this)
    local node = rawget(this, "__node")
    Player.goTo(node, node.frame - 1, false)
end

function methods.nextScene()
end

function methods.prevScene()
end

-- What the constructors made by Flash call, with pairs of a frame and its function. Here, and only
-- here, frames count from 0.
function methods.addFrameScript(this, ...)
    local node = rawget(this, "__node")
    for i = 1, select("#", ...), 2 do
        local frame, fn = select(i, ...)
        setFrameScript(node, frame, fn)
    end
end

-- `frame` is a number from 1 or a label.
function goTo(this, frame, plays)
    local node = rawget(this, "__node")
    if node.kind ~= "clip" then
        return
    end
    local target = node:frameOf(frame)
    if not target then
        AVMRuntime.throw("ArgumentError", 2109, "Frame label " .. AVMValues.text(frame)
            .. " not found in scene Scene 1.")
    end
    Player.goTo(node, AVMValues.int(target), plays)
end

-- `frame` is a number from 0 or a label, and a null `fn` takes out the script it had. The ones of a
-- node that is no clip never run.
function setFrameScript(node, frame, fn)
    if type(frame) == "string" then
        frame = node:frameOf(frame) or 1
    else
        frame = frame + 1
    end
    fn = fn ~= NULL and fn or nil
    node.frameScripts = node.frameScripts or {}
    node.frameScripts[frame] = fn

    -- the clip can be in that frame already
    if fn and frame == node.frame then
        node.isScriptDone = false
        node:markUp("hasScripts")
    end
end

-- An array of FrameLabel, in the order of the frames.
function labelsOf(node)
    local list = {}
    for name, frame in pairs(node.timeline and node.timeline.labels or {}) do
        list[#list + 1] = { name = name, frame = frame }
    end
    table.sort(list, isBefore)
    for i, label in ipairs(list) do
        list[i] = AVMClass.construct(display.FrameLabel, label.name, label.frame)
    end
    return AVMArray.of(list, #list)
end

function isBefore(label, other)
    return label.frame < other.frame
end

-- The scenes of a file are not read: a clip has one, with all its frames.
function sceneOf(node)
    local scene = AVMClass.construct(display.Scene)
    scene.labels = labelsOf(node)
    scene.numFrames = node.count or 1
    return scene
end

function newNode(traits)
    return Script.nodeFor(traits, MovieClip)
end

Bridge.MovieClip = {
    methods = methods,
    getters = getters,
    setters = setters,
    newNode = newNode,
    kindOfNode = "clip",
}

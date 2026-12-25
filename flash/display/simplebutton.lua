-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- flash.display.SimpleButton: three looks and the area that takes the pointer, each a display
-- object. In the node only one look is its child at a time, so the renderer and the pointer need to
-- know nothing of buttons.
-- References: chapter 12 of https://open-flash.github.io/mirrors/swf-spec-19.pdf,
-- https://github.com/ruffle-rs/ruffle/blob/master/core/src/display_object/avm2_button.rs and
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/display/SimpleButton.html
SimpleButton = DisplayObjectContainer:extend()

SimpleButton.kind = "button"

local rawget = rawget

local NULL = AVMValues.NULL

local media = AVMNatives.package("flash.media")

local makeState, showState

function SimpleButton:new(movie, id)
    SimpleButton.super.new(self, movie, id)
    self.states = {} -- one node for each of SwfButton.UP..HIT, false for an empty one
    self.state = SwfButton.UP
    self.enabled = true
    self.useHandCursor = true
    self.hasButton = true
end

-- Makes the states that the file has for it.
function SimpleButton:start()
    local states = self.id and self.file:button(self.id)
    if states then
        for state = SwfButton.UP, SwfButton.HIT do
            self.states[state] = makeState(self, states[state])
        end
    end
    showState(self)
end

function SimpleButton:setState(state)
    if self.state ~= state then
        self.state = state
        showState(self)
    end
end

-- A button takes the pointer where its hit state is, seen or not.
function SimpleButton:contains(x, y)
    local hit = self.states[SwfButton.HIT]
    if not hit then
        return false
    end
    local hitX, hitY = hit:fromParent(x, y)
    return hitX ~= nil and hit:contains(hitX, hitY)
end

function SimpleButton:contentBounds()
    local x0, y0, x1, y1 = SimpleButton.super.contentBounds(self)
    local hit = self.states[SwfButton.HIT]
    if hit then
        x0, y0, x1, y1 = Bounds.union(x0, y0, x1, y1, hit:parentBounds())
    end
    return x0, y0, x1, y1
end

-- The node of a state, false for an empty one. A state with one thing is that thing; with more, a
-- container of them.
function makeState(button, placements)
    local children = {}
    for _, placement in ipairs(placements) do
        local child = Symbol.instantiate(button.movie, placement.id, placement.ratio)
        if child then
            MovieClip.applyPlacement(child, placement)
            if child.start then
                child:start()
            end
            children[#children + 1] = child
        end
    end
    if #children == 0 then
        return false
    end
    if #children == 1 then
        return children[1]
    end

    local state = DisplayObjectContainer(button.movie)
    for i, child in ipairs(children) do
        state:insert(child, i - 1)
    end
    return state
end

-- Puts the look of the current state in the button, in place of the one that is there.
function showState(button)
    local wanted = button.states[button.state] or nil
    local shown = button.children[1]
    if shown == wanted then
        return
    end
    if shown then
        DisplayObjectContainer.remove(button, shown)
    end
    if not wanted then
        return
    end
    if wanted.parent then
        wanted.parent:remove(wanted)
    end
    button:insert(wanted, 0)
    if wanted.class or wanted.hasNew then
        button:markUp("hasNew")
    end
end

-- What the scripts see.

local getters, setters = {}, {}

local init, newNode, lookOf, setLook

function getters.upState(this)
    return lookOf(this, SwfButton.UP)
end

function setters.upState(this, value)
    setLook(this, SwfButton.UP, value)
end

function getters.overState(this)
    return lookOf(this, SwfButton.OVER)
end

function setters.overState(this, value)
    setLook(this, SwfButton.OVER, value)
end

function getters.downState(this)
    return lookOf(this, SwfButton.DOWN)
end

function setters.downState(this, value)
    setLook(this, SwfButton.DOWN, value)
end

function getters.hitTestState(this)
    return lookOf(this, SwfButton.HIT)
end

function setters.hitTestState(this, value)
    setLook(this, SwfButton.HIT, value)
end

function getters.enabled(this)
    return rawget(this, "__node").enabled ~= false
end

function setters.enabled(this, value)
    rawget(this, "__node").enabled = AVMValues.truthy(value)
end

function getters.useHandCursor(this)
    return rawget(this, "__node").useHandCursor ~= false
end

function setters.useHandCursor(this, value)
    rawget(this, "__node").useHandCursor = AVMValues.truthy(value)
end

function getters.trackAsMenu()
    return false
end

function setters.trackAsMenu()
end

-- The sounds of a button are not played: what a script writes is dropped, and what it reads is new.
function getters.soundTransform()
    return AVMClass.construct(media.SoundTransform)
end

function setters.soundTransform()
end

-- `state` is one of SwfButton.UP, OVER, DOWN and HIT: 1 to 4.
function lookOf(this, state)
    return Script.of(rawget(this, "__node").states[state] or nil)
end

-- `look` is a display object, null for none.
function setLook(this, state, look)
    local node = rawget(this, "__node")
    node.states[state] = Script.node(look) or false
    if state == node.state then
        showState(node)
    end
end

-- One that is not given keeps what the file has for it.
function init(this, up, over, down, hit)
    for state, look in ipairs({ up or NULL, over or NULL, down or NULL, hit or NULL }) do
        if look ~= NULL then
            setLook(this, state, look)
        end
    end
end

function newNode(traits)
    return Script.nodeFor(traits, SimpleButton)
end

Bridge.SimpleButton = {
    init = init,
    getters = getters,
    setters = setters,
    newNode = newNode,
}

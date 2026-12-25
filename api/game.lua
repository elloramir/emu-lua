-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The movie, for plugins. Its objects are tables of Lua: a plugin reads `object.name`, writes it,
-- and calls `object:method(...)` as the scripts do. See avm/values.lua for what the values are.
Game = {}

Game.NULL = AVMValues.NULL -- the null of the scripts. `undefined` is nil

-- The object `stage` of the scripts, nil while there is no movie.
function Game.stage()
    return Player.stage and Player.stage.script
end

-- The object of the movie that was opened, nil while there is none.
function Game.root()
    local node = Player.stage and Player.stage.children[1]
    return node and Script.of(node)
end

-- A class by its name, "flash.display.Sprite": of any file that was loaded, when it is in use, or
-- of the first one. For what is static, and for Game.new. Nil when there is none.
function Game.class(name)
    name = name:gsub("::", ".")
    for traits in pairs(AVMClass.made) do
        if Patches.nameOf(traits) == name then
            return traits.class
        end
    end
    return Player.domain and Player.domain:named(name)
end

-- `new name(...)`.
function Game.new(name, ...)
    local class = Game.class(name)
    assert(class, "there is no class " .. name)
    return AVMClass.construct(class, ...)
end

-- The name of the class of an object, "flash.display.Sprite". Nil for what is not one.
function Game.classOf(object)
    local traits = type(object) == "table" and getmetatable(object)
    return traits and traits.ancestors and Patches.nameOf(traits) or nil
end

-- A function(this, ...) of Lua as a Function that the scripts can take.
function Game.callback(fn)
    return AVMRuntime.functionOf(fn)
end

-- Where the mouse is on the movie.
function Game.mouse()
    return Pointer.x, Pointer.y
end

-- The object the mouse is on, that a click would be for. Nil while there is no movie.
function Game.underMouse()
    return Player.stage and Script.of(Pointer.target(Player.stage))
end

-- A point of the movie -> of the window. The hook `draw` is in the first, and `gui` in the second.
function Game.toWindow(x, y)
    local scale, left, top = Player.stage:fit()
    return left + x * scale, top + y * scale
end

function Game.fromWindow(x, y)
    return Player.stage:fromWindow(x, y)
end

-- For main.lua: what the plugins draw over the movie, in its own coordinates.
function Game.draw()
    if not Hooks.has("draw") then
        return
    end
    local stage = Player.stage
    local scale, left, top = stage:fit()
    love.graphics.push("all")
    love.graphics.setScissor(left, top, math.ceil(stage.stageWidth * scale),
        math.ceil(stage.stageHeight * scale))
    love.graphics.translate(left, top)
    love.graphics.scale(scale)
    Hooks.paint("draw")
    love.graphics.pop()
end

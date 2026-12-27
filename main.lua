-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Entry point: `love . [url or path of a swf]`. Loads the modules of the main thread in order (all
-- of them are globals), opens the movie and plays it. The worker threads have their own lists, in
-- jobs/tasks/.

-- The compiled methods of a movie are many and long, and the defaults of LuaJIT are for programs
-- much smaller: past them it throws away all the machine code it made and starts again.
-- maxmcode is in KB. And it would compile what has run only 56 times, or a way out of that taken 10
-- times: most of what runs while a movie starts never runs again, and making machine code of it
-- took more time than running it.
-- Reference: https://luajit.org/running.html
if jit then
    jit.opt.start(
        "maxtrace=8000", "maxmcode=262144","maxrecord=20000",
        "maxside=2000",  "maxsnap=2000",   "hotloop=200",
        "hotexit=200")
end

bit    = require("bit")
ffi    = require("ffi")
utf8   = require("utf8")
socket = require("socket")

require("libs.init")
require("math.init")
require("jobs.init")
require("swf.init")
require("render.init")
require("avm.init")
require("player.init")
require("flash.init")
require("api.init")

Memory.start()

local stage
local isPlaying = false -- the movie is on the stage
local message = ""      -- what the window says until then
local nextFrame = 0     -- when the next frame can start, for the limit of frames

local waitForFrame, onBytes, onMovie, parametersOf

function love.load(args)
    love.window.maximize() -- conf.lua has no option for it
    love.keyboard.setKeyRepeat(true)
    Settings.load()
    love.window.setVSync(Settings.vsync and 1 or 0)

    local address = Launcher.first(args and args[1])
    AppMenu.start(address)
    Plugins.load()
    if not address then
        return
    end
    Http.base = address
    Player.systemDomain = AVMDomain()
    Player.domain = AVMDomain(Player.systemDomain)
    message = "loading " .. address

    stage = Stage()
    Player.start(stage)
    Http.request(address, nil, onBytes, address)
end

function love.update(dt)
    Memory.update()
    Plugins.update(dt)
    if not stage then
        return
    end
    Stage.marginTop = AppMenu.height()
    Jobs.update()
    SocketLink.update()
    Media.update()
    if isPlaying then
        Input.update(dt)
    end
    Player.update(dt)
end

function love.draw()
    love.graphics.clear(0, 0, 0, 1)
    if isPlaying then
        stage:draw(Player.lateness)
        Game.draw()
    else
        love.graphics.print(message, 10, AppMenu.height() + 10)
    end
    AppMenu.draw()
    waitForFrame()
end

function love.quit()
    SharedObject.flushAll()
    Plugins.unload()
    JobPool.shutdownAll()
end

function love.filedropped(file)
    Launcher.open(file:getFilename())
end

-- What happens goes to the menu first, then to the plugins, and to the movie when none of them took
-- it. What was let go is always told to the movie: it knows that it was pressed.

function love.mousemoved(x, y)
    if Gui.mouseMoved(x, y) or not isPlaying then
        return
    end
    if Hooks.fire("mouseMove", stage:fromWindow(x, y)) then
        Input.mouseMoved(stage, x, y)
    end
end

function love.wheelmoved(_, y)
    if Gui.wheelMoved(y) or not isPlaying or y == 0 then
        return
    end
    if Hooks.fire("mouseWheel", y) then
        Input.wheel(stage, y > 0 and 1 or -1)
    end
end

function love.mousepressed(x, y, button)
    -- the menu and the movie have only one button, and the plugins all of them
    local isOfMenu = Gui.mouseMoved(x, y)
    if button == 1 then
        isOfMenu = Gui.mousePressed(x, y)
    end
    if isOfMenu or not isPlaying then
        return
    end
    local stageX, stageY = stage:fromWindow(x, y)
    if Hooks.fire("mouseDown", stageX, stageY, button) and button == 1 then
        Input.mousePressed(stage, x, y)
    end
end

function love.mousereleased(x, y, button, _, presses)
    if isPlaying then
        local stageX, stageY = stage:fromWindow(x, y)
        Hooks.fire("mouseUp", stageX, stageY, button)
    end
    if button ~= 1 then
        return
    end
    -- one that was pressed on the movie ends there, wherever it is
    local isOfMenu = Gui.mouseReleased(x, y)
    if isPlaying and (Pointer.pressed or not isOfMenu) then
        Input.mouseReleased(stage, x, y, presses)
    end
end

function love.keypressed(key)
    -- as in the player, escape always leaves the full screen
    if key == "escape" and love.window.getFullscreen() then
        love.window.setFullscreen(false)
    end
    if AppMenu.keyPressed(key) or Gui.keyPressed(key) then
        return
    end
    if isPlaying and Hooks.fire("keyDown", key) then
        Input.key(stage, "keyDown", key)
    end
end

function love.keyreleased(key)
    if isPlaying then
        Hooks.fire("keyUp", key)
        Input.key(stage, "keyUp", key)
    end
end

function love.textinput(text)
    if not Gui.textInput(text) and isPlaying and Hooks.fire("text", text) then
        Input.text(text)
    end
end

-- Keeps the frames at the limit of the options, by when each should start: one that was late does
-- not delay the ones after it.
function waitForFrame()
    if Settings.maxFps <= 0 then
        return
    end
    local now = love.timer.getTime()
    nextFrame = math.max(nextFrame + 1 / Settings.maxFps, now - 1 / Settings.maxFps)
    if nextFrame > now then
        love.timer.sleep(nextFrame - now)
    end
end

function onBytes(response, address)
    if response.code ~= 200 then
        message = "could not open " .. address .. " (" .. response.code .. ")"
        print(message)
        AppMenu.fail(message)
        return
    end
    MovieLoader.load(response.body, Player.domain, onMovie, address)
end

function onMovie(result, address)
    if result.error or not result.movie then
        message = "could not read " .. address .. ": " .. tostring(result.error)
        print(message)
        AppMenu.fail(message)
        return
    end
    local movie, root = result.movie, result.node
    stage.stageWidth, stage.stageHeight = movie:size()
    stage.frameRate = movie.file.frameRate
    stage.color = movie.file.background or stage.color
    Player.domain = movie.domain

    root.info = LoaderInfo.ofRoot(movie, address, parametersOf(address))
    -- stage.loaderInfo is the one of the main movie: preloaders ask it for the bytes
    stage.info = root.info
    isPlaying = true
    Player.show(root, stage)
    print("playing " .. address)
    Settings.remember(address)
    Hooks.fire("movie", root.script, address)
end

-- The query of the address is what a movie finds in loaderInfo.parameters, as it was written: %20
-- is not made a space.
function parametersOf(address)
    local parameters = AVMClass.construct(AVMNatives.Object)
    for name, value in (address:match("%?([^#]*)") or ""):gmatch("([^&=]+)=([^&]*)") do
        parameters[name] = value
    end
    return parameters
end

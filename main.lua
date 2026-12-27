-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Entry point: `emulua [url or path of a swf]`. Loads the modules of the main thread in order (all
-- of them are globals), opens the movie and plays it. The worker threads have their own lists, in
-- jobs/tasks/.
--
-- The program (native/emu_lua.c) runs this file from the folder data/ that is beside it, opens the
-- window that Main asks for, and calls its functions: `start` once, `frame` for each frame, `stop`
-- at the end, and `fail` after an error in one of the others.

-- The defaults of LuaJIT are for much smaller programs, and the methods of a movie are many and
-- long. Past maxtrace or maxmcode LuaJIT throws away all its machine code and starts again, and
-- past the other limits (max...) it leaves code to the interpreter.
--
-- It would also compile a loop that ran only 56 times (hotloop), or a way out of one that was taken
-- 10 times (hotexit). Most of what runs while a movie starts never runs again, and to compile it
-- takes longer than to run it.
-- Reference: https://luajit.org/running.html
jit.opt.start(
    "maxtrace=8000",
    "maxmcode=262144", -- KB
    "maxrecord=20000",
    "maxside=2000",
    "maxsnap=2000",
    "hotloop=200",
    "hotexit=200"
)

bit = require("bit")

require("libs.classic")
require("platform.init")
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

Main = {
    title = "emu-lua",
    width = 960,
    height = 550,
}

local ICON = "../emu.ico" -- from data/: it is beside the program

local stage
local isPlaying = false -- the movie is on the stage
local message = ""      -- what the window says until then
local nextFrame = 0     -- when the next frame can start, for the limit of frames

local problem = nil     -- the text of the error that stopped it
local lastFrame = 0     -- when the last frame started

local handlers = {} -- see Window.poll

local showIcon, update, draw, waitForFrame, onBytes, onMovie, giveUp, parametersOf

-- `argument` is what the command line has, nil for nothing.
function Main.start(argument)
    showIcon()
    Window.maximize()
    Settings.load()
    Window.setVsync(Settings.vsync)
    lastFrame = Native.emu_time()

    local address = Launcher.first(argument)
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

function Main.frame()
    -- the real time: the one of System can be another, in the tests
    local now = Native.emu_time()
    Window.frameTime, lastFrame = now - lastFrame, now
    Window.poll(handlers)
    if not problem then
        update(Window.frameTime)
    end
    draw()
    waitForFrame()
    Window.answerCaptures()
end

function Main.stop()
    SharedObject.flushAll()
    Plugins.unload()
    JobPool.shutdownAll()
end

-- An error that nothing caught: the window shows it until it is closed.
function Main.fail(text)
    io.stderr:write(text, "\n")
    if os.getenv("EMU_HEADLESS") then
        System.quit() -- nobody would see it
    end
    problem = text
end

function showIcon()
    local file = Files.read(ICON)
    if file then
        Window.setIcon(file)
    end
end

function update(dt)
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

function draw()
    Draw.reset()
    Draw.clear(0, 0, 0, 1)
    if problem then
        Draw.text(problem, 10, 10)
        return
    end
    if isPlaying then
        stage:draw(Player.lateness)
        Game.draw()
    else
        Draw.text(message, 10, AppMenu.height() + 10)
    end
    AppMenu.draw()
end

-- Holds the frames to the limit of the options. Each has a time when it should start, so one that
-- is late does not delay the ones after it.
function waitForFrame()
    if Settings.maxFps <= 0 then
        return
    end
    local now = System.time()
    local duration = 1 / Settings.maxFps
    nextFrame = math.max(nextFrame + duration, now - duration)
    if nextFrame > now then
        System.sleep(nextFrame - now)
    end
end

function handlers.fileDropped(path)
    Launcher.open(path)
end

-- A press goes to the menu first, then to the plugins, and to the movie when none of them took it.
-- A release goes to the plugins first, then to the menu and the movie. One that was pressed on the
-- movie ends there, wherever it is.

function handlers.mouseMoved(x, y)
    if Gui.mouseMoved(x, y) or not isPlaying then
        return
    end
    if Hooks.fire("mouseMove", stage:fromWindow(x, y)) then
        Input.mouseMoved(stage, x, y)
    end
end

function handlers.wheelMoved(_, y)
    if Gui.wheelMoved(y) or not isPlaying or y == 0 then
        return
    end
    if Hooks.fire("mouseWheel", y) then
        Input.wheel(stage, y > 0 and 1 or -1)
    end
end

function handlers.mousePressed(x, y, button)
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

function handlers.mouseReleased(x, y, button, presses)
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

function handlers.keyPressed(key)
    -- as in the player, escape always leaves the full screen
    if key == "escape" and Window.isFullscreen() then
        Window.setFullscreen(false)
    end
    if AppMenu.keyPressed(key) or Gui.keyPressed(key) then
        return
    end
    if isPlaying and Hooks.fire("keyDown", key) then
        Input.key(stage, "keyDown", key)
    end
end

function handlers.keyReleased(key)
    if isPlaying then
        Hooks.fire("keyUp", key)
        Input.key(stage, "keyUp", key)
    end
end

function handlers.textTyped(text)
    if not Gui.textInput(text) and isPlaying and Hooks.fire("text", text) then
        Input.text(text)
    end
end

function onBytes(response, address)
    if response.code ~= 200 then
        giveUp("could not open " .. address .. " (" .. response.code .. ")")
        return
    end
    MovieLoader.load(response.body, Player.domain, onMovie, address)
end

function onMovie(result, address)
    if result.error or not result.movie then
        giveUp("could not read " .. address .. ": " .. tostring(result.error))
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

-- The movie can not be played: `text` says why, in the window, the terminal and the menu.
function giveUp(text)
    message = text
    print(text)
    AppMenu.fail(text)
end

-- The query of the address is what a movie finds in loaderInfo.parameters, as it was written: %20
-- is not made a space.
function parametersOf(address)
    local parameters = AVMClass.construct(AVMNatives.Object)
    local query = address:match("%?([^#]*)") or ""
    for name, value in query:gmatch("([^&=]+)=([^&]*)") do
        parameters[name] = value
    end
    return parameters
end

Main.handlers = handlers

return Main

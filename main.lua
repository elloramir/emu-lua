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
    jit.opt.start("maxtrace=8000", "maxmcode=262144", "maxrecord=20000", "maxside=2000",
        "maxsnap=2000", "hotloop=200", "hotexit=200")
end

require("libs.classic")
bit = require("bit")
ffi = require("ffi")
utf8 = require("utf8")
socket = require("socket")
require("libs.json")

-- what the user chose
require("player.settings")

-- shapes, matrices and colors
require("math.bounds")
require("math.affine")
require("math.color")
require("math.shelfpacker")

-- asynchronous work: coroutines here, and tasks for the worker threads
require("jobs.jobpool")
require("jobs.pools")
require("jobs.jobs")

-- the SWF format
require("swf.inflate")
require("swf.reader")
require("swf.abcreader")
require("swf.abcpool")
require("swf.abc")
require("swf.filters")
require("swf.ops")
require("swf.button")
require("swf.shaperecords")
require("swf.shapestyles")
require("swf.shapebuilder")
require("swf.shape")
require("swf.font")
require("swf.text")
require("swf.edittext")
require("swf.morph")
require("swf.bitmap")
require("swf.sound")
require("swf.timeline")
require("swf.tags")
require("swf.file")

-- from a shape to its triangles
require("math.earcut")
require("math.rings")
require("math.tessellator")
require("math.triangles")

-- what the GPU reads
require("render.vertex")
require("render.floatimage")
require("render.painttable")
require("render.blend")
require("render.shader")
require("render.paintatlas")
require("render.instancebuffer")
require("render.mesh")

-- from the display list to the screen
require("render.geometrybuilder")
require("render.geometrycache")
require("render.scalegrid")
require("render.filterpass")
require("render.framebuffer")
require("render.backdrop")
require("render.filtercache")
require("render.matrixstack")
require("render.fragment")
require("render.batchcompiler")
require("render.workbudget")
require("render.batch")
require("render.renderer")

-- the virtual machine of ActionScript 3
require("avm.init")

-- what the classes of Flash are made with
require("player.bytebuffer")
require("player.bytemethods")
require("player.clock")
require("player.events")
require("player.script")
require("player.filters")
require("player.media")
require("player.display.bitmappixels")
require("player.text.fontface")
require("player.text.fontbook")
require("player.text.htmltext")
require("player.text.textlayout")
require("player.text.textmesh")

-- the API of Flash: flash/bridge.lua lists it all, and each file leaves its class there
require("flash.bridge")
require("flash.constants")
require("flash.unsupported")

-- flash.events
require("flash.events.eventdispatcher")
require("flash.events.event")
require("flash.events.types")

-- flash.utils
require("flash.utils.bytearray")
require("flash.utils.dictionary")
require("flash.utils.timer")
require("flash.utils.functions")

-- flash.system
require("flash.system.applicationdomain")
require("flash.system.securitydomain")
require("flash.system.loadercontext")
require("flash.system.security")
require("flash.system.system")
require("flash.system.capabilities")

-- flash.geom
require("flash.geom.point")
require("flash.geom.rectangle")
require("flash.geom.matrix")
require("flash.geom.vector3d")
require("flash.geom.colortransform")
require("flash.geom.perspectiveprojection")
require("flash.geom.transform")

-- flash.filters
require("flash.filters.bitmapfilter")
require("flash.filters.types")

-- flash.display: a class comes after the one its node extends, and Shape and Sprite after
-- Graphics, whose getter they share
require("flash.display.displayobject")
require("player.display.nodeplace")
require("flash.display.interactiveobject")
require("flash.display.displayobjectcontainer")
require("flash.display.graphics")
require("flash.display.shape")
require("flash.display.bitmap")
require("flash.display.bitmapdata")
require("flash.display.sprite")
require("flash.display.movieclip")
require("flash.display.framelabel")
require("flash.display.scene")
require("flash.display.simplebutton")
require("flash.display.loader")
require("flash.display.loaderinfo")
require("flash.display.stage")

-- flash.text
require("flash.text.font")
require("flash.text.textformat")
require("flash.text.stylesheet")
require("flash.text.textfield")
require("flash.text.statictext")
require("flash.text.textlinemetrics")

-- flash.media
require("flash.media.soundtransform")
require("flash.media.soundchannel")
require("flash.media.soundmixer")
require("flash.media.sound")

-- flash.net
require("flash.net.urlrequest")
require("flash.net.urlrequestheader")
require("flash.net.urlvariables")
require("flash.net.urlloader")
require("flash.net.socket")
require("flash.net.sharedobject")
require("flash.net.functions")

-- flash.ui
require("flash.ui.keyboard")
require("flash.ui.mouse")
require("flash.ui.contextmenu")
require("flash.ui.contextmenuitem")

-- the player: a file put to run, and its frames
require("player.display.graphicshape")
require("player.symbol")
require("player.movie")
require("player.player")

-- network
require("libs.fetch")
require("player.net.http")
require("player.net.socketlink")
require("player.net.movieloader")

-- mouse and keyboard
require("player.input.keycodes")
require("player.input.modifiers")
require("player.input.pointer")
require("player.input.focus")
require("player.input.textediting")
require("player.input.input")

-- the menu of the window
require("player.launcher")
require("player.ui.gui")
require("player.ui.appmenu")

-- now that every file left its class there, make them
Bridge.connect()

local stage
local isPlaying = false -- the movie is on the stage
local message = "" -- what the window says until then
local nextFrame = 0 -- when the next frame can start, for the limit of frames

local waitForFrame, onBytes, onMovie, parametersOf

function love.load(args)
    love.keyboard.setKeyRepeat(true)
    Settings.load()
    love.window.setVSync(Settings.vsync and 1 or 0)

    local address = Launcher.first(args and args[1])
    AppMenu.start(address)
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
    else
        love.graphics.print(message, 10, AppMenu.height() + 10)
    end
    AppMenu.draw()
    waitForFrame()
end

function love.quit()
    SharedObject.flushAll()
    JobPool.shutdownAll()
end

function love.filedropped(file)
    Launcher.open(file:getFilename())
end

-- What happens goes to the menu first, and to the movie only when it is not for the menu.

function love.mousemoved(x, y)
    if not Gui.mouseMoved(x, y) and isPlaying then
        Input.mouseMoved(stage, x, y)
    end
end

function love.wheelmoved(_, y)
    if not Gui.wheelMoved() and isPlaying and y ~= 0 then
        Input.wheel(stage, y > 0 and 1 or -1)
    end
end

function love.mousepressed(x, y, button)
    if button == 1 and not Gui.mousePressed(x, y) and isPlaying then
        Input.mousePressed(stage, x, y)
    end
end

function love.mousereleased(x, y, button, _, presses)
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
    if isPlaying then
        Input.key(stage, "keyDown", key)
    end
end

function love.keyreleased(key)
    if isPlaying then
        Input.key(stage, "keyUp", key)
    end
end

function love.textinput(text)
    if not Gui.textInput(text) and isPlaying then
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
    isPlaying = true
    Player.show(root, stage)
    print("playing " .. address)
    Settings.remember(address)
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

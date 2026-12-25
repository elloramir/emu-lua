-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The bar on top of the window and what it opens: the address of a movie, and the options
-- (player/settings.lua). main.lua gives it the events before the movie.
AppMenu = {}

local FPS_PERIOD = 0.5 -- seconds between two readings of the frame rate
local SIDE = 8 -- pixels from the frame rate to the side of the window
local MEGABYTE = 1024 * 1024

local FILE_ITEMS = { "Open...", "Reload", "Clear recent", "Quit" }
local VIEW_ITEMS = { "Menu bar", "Frame rate", "Full screen" }
local OPTION_ITEMS = { "Rendering and loading..." }

local FPS_LIMITS = { { "60", 60 }, { "100", 100 }, { "144", 144 }, { "240", 240 }, { "None", 0 } }
local SAMPLES = { { "Off", 0 }, { "2x", 2 }, { "4x", 4 }, { "8x", 8 } }

local isOpening, isChoosing = false, false -- the windows that are open
local isOptionsInFront = false -- of the other window: the last one that was asked for is
local address = "" -- in the text input
local current = nil -- the one that is playing
local problem = nil -- why the last one did not open
local cacheSize = nil -- bytes, nil when it was not counted yet
local fps = { text = "", frames = 0, since = 0, longest = 0 }

local fileMenu, viewMenu, optionsMenu, openWindow, optionsWindow, submit, countFrame, redrawAll

-- `playing` is the address that is open, nil for none.
function AppMenu.start(playing)
    current = playing
    address = playing or Settings.recent[1] or ""
    if not playing then
        AppMenu.askAddress()
    end
end

function AppMenu.askAddress()
    isOpening, isOptionsInFront = true, false
    Gui.focus("address")
end

-- Tells why a movie did not open.
function AppMenu.fail(text)
    problem = text
    AppMenu.askAddress()
end

-- The room it takes from the movie, in pixels.
function AppMenu.height()
    return Settings.showsBar and Gui.BAR_HEIGHT or 0
end

function AppMenu.draw()
    countFrame()
    Gui.beginFrame()
    if isChoosing and not isOptionsInFront then
        optionsWindow()
    end
    if isOpening then
        openWindow()
    end
    if isChoosing and isOptionsInFront then
        optionsWindow()
    end
    if Settings.showsBar then
        Gui.beginBar()
        if Settings.showsFps then
            Gui.barStatus(fps.text)
        end
        fileMenu()
        viewMenu()
        optionsMenu()
        Gui.endBar()
    elseif Settings.showsFps then
        Gui.overlay(fps.text, SIDE, SIDE)
    end
    Gui.endFrame()
end

-- The keys of the menu. Answers whether it was one.
function AppMenu.keyPressed(key)
    local isControl = love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui")
    if key == "f1" then
        Settings.showsBar = not Settings.showsBar
        Settings.save()
    elseif key == "f11" then
        love.window.setFullscreen(not love.window.getFullscreen(), "desktop")
    elseif key == "o" and isControl then
        AppMenu.askAddress()
    elseif key == "f5" and current then
        Launcher.open(current)
    else
        return false
    end
    return true
end

function fileMenu()
    if not Gui.beginMenu("File", FILE_ITEMS) then
        return
    end
    if Gui.menuItem("Open...", "Ctrl+O") then
        AppMenu.askAddress()
    end
    if Gui.menuItem("Reload", "F5") and current then
        Launcher.open(current)
    end
    if Gui.menuItem("Clear recent") then
        Settings.recent = {}
        Settings.save()
    end
    if Gui.menuItem("Quit") then
        love.event.quit()
    end
    Gui.endMenu()
end

function viewMenu()
    if not Gui.beginMenu("View", VIEW_ITEMS) then
        return
    end
    if Gui.menuItem("Menu bar", "F1", Settings.showsBar) then
        Settings.showsBar = not Settings.showsBar
        Settings.save()
    end
    if Gui.menuItem("Frame rate", nil, Settings.showsFps) then
        Settings.showsFps = not Settings.showsFps
        Settings.save()
    end
    if Gui.menuItem("Full screen", "F11", love.window.getFullscreen()) then
        love.window.setFullscreen(not love.window.getFullscreen(), "desktop")
    end
    Gui.endMenu()
end

function optionsMenu()
    if not Gui.beginMenu("Options", OPTION_ITEMS) then
        return
    end
    if Gui.menuItem("Rendering and loading...") then
        isChoosing, isOptionsInFront, cacheSize = true, true, nil
    end
    Gui.endMenu()
end

function openWindow()
    isOpening = Gui.beginWindow("Open a movie", 460)
    Gui.label("Address (http, https) or file of a SWF:")
    local isEntered
    address, isEntered = Gui.textInputLine("address", address, "https://... or /path/to/movie.swf")
    if Gui.button("Open") or isEntered then
        submit(address)
    end
    if problem then
        Gui.label(problem)
    end
    if #Settings.recent > 0 then
        Gui.separator("Recent")
    end
    for _, old in ipairs(Settings.recent) do
        if Gui.button(old) then
            submit(old)
        end
    end
    Gui.label("A file can also be dropped on the window.", true)
    Gui.endWindow()
end

function submit(text)
    local found, why = Launcher.resolve(text)
    if not found then
        problem = why
        return
    end
    Launcher.open(found)
end

function optionsWindow()
    isChoosing = Gui.beginWindow("Options", 430)
    local hasChanged, isNew = false, false

    Gui.separator("Rendering")
    Settings.vsync, isNew = Gui.checkbox("Vertical sync (at most the rate of the monitor)",
        Settings.vsync)
    if isNew then
        love.window.setVSync(Settings.vsync and 1 or 0)
    end
    hasChanged = hasChanged or isNew
    Settings.maxFps, isNew = Gui.choice("Frame limit", FPS_LIMITS, Settings.maxFps)
    hasChanged = hasChanged or isNew
    Settings.samples, isNew = Gui.choice("Antialiasing", SAMPLES, Settings.samples)
    if isNew then
        redrawAll()
    end
    hasChanged = hasChanged or isNew
    Settings.smoothMotion, isNew = Gui.checkbox("Smooth motion between frames of the movie",
        Settings.smoothMotion)
    hasChanged = hasChanged or isNew
    Settings.spreadsWork, isNew = Gui.checkbox("Spread the work of a tick over some frames",
        Settings.spreadsWork)
    hasChanged = hasChanged or isNew
    Settings.softFilters, isNew = Gui.checkbox("Glows, blurs and shadows", Settings.softFilters)
    if isNew then
        redrawAll()
    end
    hasChanged = hasChanged or isNew

    Gui.separator("Loading")
    Settings.lazyShapes, isNew = Gui.checkbox("Lazy shapes (show a file before all is made)",
        Settings.lazyShapes)
    hasChanged = hasChanged or isNew
    Settings.cache, isNew = Gui.checkbox("Keep what is downloaded", Settings.cache)
    hasChanged = hasChanged or isNew
    cacheSize = cacheSize or Http.cacheSize()
    if Gui.button(("Clear the cache (%.0f MB)"):format(cacheSize / MEGABYTE)) then
        Http.clearCache()
        cacheSize = nil
    end
    Gui.endWindow()
    if hasChanged then
        Settings.save()
    end
end

-- What every object looks like can be another now.
function redrawAll()
    if Player.stage then
        Player.stage:redrawTree()
    end
end

function countFrame()
    local now = love.timer.getTime()
    fps.frames = fps.frames + 1
    fps.longest = math.max(fps.longest, love.timer.getDelta())
    if now - fps.since < FPS_PERIOD then
        return
    end
    fps.text = ("%.0f fps   longest %.0f ms"):format(
        fps.frames / (now - fps.since), fps.longest * 1000)
    fps.frames, fps.since, fps.longest = 0, now, 0
end

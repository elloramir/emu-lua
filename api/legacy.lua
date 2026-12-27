-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The `love` that older plugins call: the few functions of that engine they need, made with the
-- modules of platform/. Nothing else uses it, and a new plugin calls those modules directly.
Legacy = {}

-- A picture of the window that is given to them.
local Shot = Object:extend()

local info, capture, height, hash, encode
local mouseMoved, mousePressed, mouseReleased

function Shot:new(pixels)
    self.pixels = pixels
end

-- `format` is always "png".
function Shot:encode(_, path)
    return Files.write(path, self.pixels:toPng())
end

function info(path)
    local found = Files.info(path)
    return found and { type = "file", size = found.size, modtime = found.modified }
end

function capture(callback)
    Window.capture(function(pixels)
        callback(Shot(pixels))
    end)
end

function height()
    return (select(2, Window.size()))
end

-- Plugins ask for a digest with `hash`, and then for its hexadecimal digits with `encode`. Bytes
-- already answers the digits, so `encode` gives back what it gets.
function hash(kind, text)
    return Bytes[kind](text)
end

function encode(_, _, text)
    return text
end

-- A plugin moves the mouse of the window with these.
function mouseMoved(x, y)
    Main.handlers.mouseMoved(x, y)
end

function mousePressed(x, y, button)
    Main.handlers.mousePressed(x, y, button)
end

function mouseReleased(x, y, button, _, presses)
    Main.handlers.mouseReleased(x, y, button, presses)
end

Legacy.love = {
    timer = { getTime = System.time, sleep = System.sleep },
    filesystem = {
        read = Files.read,
        write = Files.write,
        append = Files.append,
        remove = Files.remove,
        createDirectory = Files.makeFolder,
        getDirectoryItems = Files.list,
        getSaveDirectory = Files.folder,
        getInfo = info,
    },
    -- Window.size answers the width first: the height comes after it, and is ignored
    graphics = { getWidth = Window.size, getHeight = height, captureScreenshot = capture },
    system = {
        openURL = System.openUrl,
        setClipboardText = System.setClipboard,
        getClipboardText = System.clipboard,
    },
    data = { hash = hash, encode = encode },
    mousemoved = mouseMoved,
    mousepressed = mousePressed,
    mousereleased = mouseReleased,
}

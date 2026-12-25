-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Opens another movie. A movie leaves things everywhere (classes, sockets, timers, sounds), so the
-- whole program starts again for the next one, and finds its address in a file.
-- Reference: https://love2d.org/wiki/love.event.quit
Launcher = {}

local PATH = "open.txt" -- in the save directory

-- The address to open now: the one that was asked for before the program started again, or
-- `argument`, the one of the command line. Nil for none.
function Launcher.first(argument)
    local asked = love.filesystem.read(PATH)
    if asked then
        love.filesystem.remove(PATH)
        return asked
    end
    if not argument then
        return nil
    end
    return (Launcher.resolve(argument)) or argument
end

function Launcher.open(address)
    love.filesystem.write(PATH, address)
    love.event.quit("restart")
end

-- The whole address for what somebody wrote: one of the net as it is, or else a file. Nil and why
-- when there is no such file.
function Launcher.resolve(text)
    local address = text:match("^%s*(.-)%s*$")
    if address == "" then
        return nil, "Write an address or the path of a file."
    end
    if Http.isRemote(address) then
        return address
    end

    address = address:gsub("^file://", "")
    if address:sub(1, 2) == "~/" then
        address = (os.getenv("HOME") or "~") .. address:sub(2)
    elseif address:sub(1, 1) ~= "/" and not address:find("^%a:[/\\]") then
        address = love.filesystem.getWorkingDirectory() .. "/" .. address
    end
    local file = io.open(address, "rb")
    if not file then
        return nil, "There is no such file: " .. text
    end
    file:close()
    return address
end

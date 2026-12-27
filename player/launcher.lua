-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Opens another movie. A movie leaves things everywhere (classes, sockets, timers, sounds), so the
-- whole program starts again for the next one, with its address in the command line.
Launcher = {}

-- The address to open now, from what the command line has. Nil for none.
function Launcher.first(argument)
    if not argument then
        return nil
    end
    return (Launcher.resolve(argument)) or argument
end

function Launcher.open(address)
    System.restart(address)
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

    -- in file:///C:/movie.swf the path begins at the C
    address = address:gsub("^file://", ""):gsub("^/(%a:/)", "%1")
    if ffi.os == "Windows" then
        address = address:gsub("\\", "/")
    end
    if address:sub(1, 2) == "~/" then
        address = (os.getenv("HOME") or os.getenv("USERPROFILE") or "~") .. address:sub(2)
    elseif address:sub(1, 1) ~= "/" and not address:find("^%a:/") then
        address = Files.current() .. "/" .. address
    end
    local file = io.open(address, "rb")
    if not file then
        return nil, "There is no such file: " .. text
    end
    file:close()
    return address
end

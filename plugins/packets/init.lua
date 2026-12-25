-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Shows the messages between the movie and its server, and sends others in both directions.
plugin.title = "Packets"

local MAX = 1000 -- messages, and then the oldest go away
local KEPT = 800
local WIDTH = 640
local ROWS = 9
local SHOWN = 300 -- bytes of each in the list

local packets = {} -- { text, line }, the last one last
local lines = {} -- of the ones that pass the filter
local shown = {} -- and their packets
local selected = nil -- the number of one of those
local isPaused = false
local filter, written = "", ""

local onMenu, onPacketIn, onPacketOut, onGui
local filterLine, packetList, sendLines, note, refill, passes, hidePassword

if plugin.data.isOpen == nil then
    plugin.data.isOpen = true
end

function onMenu()
    plugin.data.isOpen = not plugin.data.isOpen
end

function onPacketIn(packet)
    note("<", packet)
end

function onPacketOut(packet)
    note(">", packet)
end

function onGui()
    if not plugin.data.isOpen then
        return
    end
    plugin.data.isOpen = Gui.beginWindow("Packets", WIDTH)
    local link = Net.current()
    local status = link and "Connected to " .. link.host .. ":" .. link.port
    Gui.label(status or "Not connected", true)
    filterLine()
    isPaused = Gui.checkbox("Pause", isPaused)
    packetList()
    Gui.separator("Send")
    sendLines()
    Gui.endWindow()
end

function filterLine()
    local before = filter
    filter = Gui.textInputLine("packets.filter", filter, "Show only the ones with this text")
    if filter ~= before then
        refill()
    end
end

function packetList()
    local pressed = Gui.list("packets.list", lines, ROWS, selected)
    if pressed then
        selected = pressed
        written = Net.printable(shown[pressed].text)
    end
    if Gui.button("Copy") and selected then
        love.system.setClipboardText(shown[selected].text)
    end
    if Gui.button("Clear") then
        packets = {}
        refill()
    end
end

function sendLines()
    written = Gui.textInputLine("packets.text", written, "%xt%zm%...%")
    if Gui.button("To the server") and written ~= "" then
        Net.send(written)
    end
    if Gui.button("To the movie, as if it came from the server") and written ~= "" then
        Net.receive(written)
    end
end

function note(arrow, packet)
    if isPaused then
        return
    end
    local text = hidePassword(packet.text)
    local mark = packet.isInjected and "* " or " " -- one that a plugin sent
    local kept = { text = text, line = arrow .. mark .. Net.printable(text, SHOWN) }
    table.insert(packets, kept)
    if #packets > MAX then
        packets = { unpack(packets, #packets - KEPT + 1) }
        refill()
    elseif passes(kept) then
        table.insert(shown, kept)
        table.insert(lines, kept.line)
    end
end

function refill()
    shown, lines, selected = {}, {}, nil
    for _, packet in ipairs(packets) do
        if passes(packet) then
            table.insert(shown, packet)
            table.insert(lines, packet.line)
        end
    end
end

function passes(packet)
    return filter == "" or packet.text:lower():find(filter:lower(), 1, true) ~= nil
end

-- <login><nick>...</nick><pword>...</pword></login>: somebody can be looking at the screen.
function hidePassword(text)
    return (text:gsub("(<pword>).-(</pword>)", "%1***%2"))
end

plugin:menu("Packets", onMenu)
plugin:on("gui", onGui)
-- the last to be told: it shows what is left after the other plugins
plugin:on("packetIn", onPacketIn, -100)
plugin:on("packetOut", onPacketOut, -100)

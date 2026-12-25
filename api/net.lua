-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- The TCP connections of the movie, for plugins to see and to use. player/net/socketlink.lua hands
-- over here all that comes and goes.
--
-- A read of TCP is any piece of what was sent. The hooks `tcpIn` and `tcpOut` get those pieces as
-- they are, and `packetIn` and `packetOut` whole messages, for the protocols of text where each one
-- ends in a zero byte: XMLSocket's, and that of SmartFoxServer 1. While a plugin waits for those,
-- the end of a piece that is not a whole message is held until the rest comes.
-- Reference:
-- https://help.adobe.com/en_US/FlashPlatform/reference/actionscript/3/flash/net/XMLSocket.html
Net = {}

local ZERO = "\0" -- ends a message

local links = {} -- the ones that are open, the last one opened last

local placeOf, whole, tell

-- The connections that are open, each with `host` and `port`.
function Net.links()
    return { unpack(links) }
end

-- The last one that was opened: what the functions below use when they get no link. Nil for none.
function Net.current()
    return links[#links]
end

-- Sends a message to the server, as if the movie did. The zero at its end is put here. Answers
-- whether there was where to send it.
function Net.send(text, link)
    link = link or Net.current()
    if not link then
        return false
    end
    link:write(tell("packetOut", link, text, true))
    return true
end

-- Sends bytes as they are, that no hook sees.
function Net.sendBytes(bytes, link)
    link = link or Net.current()
    if not link then
        return false
    end
    link:write(bytes)
    return true
end

-- Gives a message to the movie, as if the server did: in the next frame, and never in the middle
-- of another one. Answers whether there was who to give it to.
function Net.receive(text, link)
    link = link or Net.current()
    if not link then
        return false
    end
    link.injected[#link.injected + 1] = text
    return true
end

-- "%xt%zm%moveToCell%1%" -> { "xt", "zm", "moveToCell", "1" }: the messages of SmartFoxServer that
-- are not XML nor JSON (for those there is Json.decode). Nil for another kind.
function Net.split(text)
    if text:sub(1, 1) ~= "%" or text:sub(-1) ~= "%" then
        return nil
    end
    local fields = {}
    for field in text:sub(2):gmatch("([^%%]*)%%") do
        fields[#fields + 1] = field
    end
    return fields
end

function Net.join(fields)
    return "%" .. table.concat(fields, "%") .. "%"
end

-- Text that can be drawn, with something in the place of what can not. `limit` is in bytes.
function Net.printable(text, limit)
    text = text:sub(1, limit or -1):gsub("%c", " ")
    if not utf8.len(text) then
        text = text:gsub("[\128-\255]", "?")
    end
    return text
end

-- For socketlink.lua.

function Net.opened(link)
    links[#links + 1] = link
    Hooks.fire("connect", link)
end

function Net.closed(link)
    local place = placeOf(link)
    if place then
        table.remove(links, place)
        Hooks.fire("disconnect", link)
    end
end

-- What is left of `bytes` after the plugins saw them. `direction` is "In" or "Out".
function Net.filter(link, direction, bytes)
    if Hooks.has("tcp" .. direction) then
        local piece = { bytes = bytes, link = link }
        bytes = Hooks.fire("tcp" .. direction, piece) and piece.bytes or ""
    end

    bytes = link.held[direction] .. bytes
    link.held[direction] = ""
    if not Hooks.has("packet" .. direction) then
        return bytes
    end
    return whole(link, direction, bytes)
end

-- The messages of Net.receive, once the movie got the end of the last one.
function Net.takeInjected(link)
    if #link.injected == 0 or not link.isBetweenMessages then
        return ""
    end
    local list = link.injected
    link.injected = {}
    for i, text in ipairs(list) do
        list[i] = tell("packetIn", link, text, true)
    end
    return table.concat(list)
end

-- Where a connection is in the list, nil for one that never opened.
function placeOf(link)
    for i, other in ipairs(links) do
        if other == link then
            return i
        end
    end
    return nil
end

-- Tells the plugins each message that is whole, and holds the rest.
function whole(link, direction, bytes)
    local messages, start = {}, 1
    local stop = bytes:find(ZERO, start, true)
    while stop do
        local text = bytes:sub(start, stop - 1)
        messages[#messages + 1] = tell("packet" .. direction, link, text, false)
        start = stop + 1
        stop = bytes:find(ZERO, start, true)
    end
    -- a hook can have had more sent or read in the meantime
    link.held[direction] = link.held[direction] .. bytes:sub(start)
    return table.concat(messages)
end

-- The bytes of a message after the plugins saw it, none when one of them stopped it.
function tell(name, link, text, isInjected)
    local packet = { text = text, link = link, isInjected = isInjected }
    if not Hooks.fire(name, packet) then
        return ""
    end
    return packet.text .. ZERO
end

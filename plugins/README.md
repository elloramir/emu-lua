# Plugins

A plugin is a folder with an `init.lua`. It runs inside the player, sees the
movie, and can change what it does.

## Using them

The player looks for plugins here and in `plugins/` of its save directory, which
on Linux is `~/.local/share/love/emu-lua/plugins/`. With the same name in both,
the one of the save directory counts.

The Plugins menu turns each one on and off, and F6 reads their files again. A
new plugin starts on. The two that come with the project start off:

- [packets](packets/init.lua) shows the messages between the movie and its
  server, and sends others.
- [inspect](inspect/init.lua) shows the class, the place and the children of the
  object under the mouse.

## Writing one

Create `plugins/hello/init.lua` in the save directory. `plugin` is the one that
is running:

```lua
plugin.title = "Hello"

local isOn = true

local function onMenu()
    isOn = not isOn
end

-- over the movie, in its coordinates
local function onDraw()
    if isOn then
        love.graphics.print("hello", 10, 10)
    end
end

-- messages from the server; "packetOut" for the ones to it
local function onPacket(packet)
    print(packet.text)
end

plugin:menu("Show or hide", onMenu)
plugin:on("draw", onDraw)
plugin:on("packetIn", onPacket)
```

A hook that answers `false` stops what it was told about, and the movie does not
get it. That works for the keys, the mouse, the messages and the requests. A
table that a hook gets, as `packet`, can be changed.

## What a plugin can do

| Call | What it does |
|---|---|
| `plugin:on(event, fn, priority)` | calls `fn` when `event` happens |
| `plugin:off(hook)` | takes a hook off |
| `plugin:after(seconds, fn)` | calls `fn` once |
| `plugin:every(seconds, fn)` | calls `fn` again and again |
| `plugin:patch(class, method, fn)` | runs `fn` instead of a method |
| `plugin:listen(object, type, fn)` | listens to an event of the movie |
| `plugin:menu(text, fn)` | adds an item to the Plugins menu |
| `plugin:save()` | keeps the table `plugin.data` |
| `plugin:log(text)` | writes a line, as `print` does |

`require("name")` loads `name.lua` of the plugin, when there is one. What its
files define as global is only theirs.

## The rest of the API

- [api/hooks.lua](../api/hooks.lua): the events, and what each hook gets.
- [api/game.lua](../api/game.lua): the objects and the classes of the movie.
- [api/net.lua](../api/net.lua): the connections, to read and send messages.
- [api/patches.lua](../api/patches.lua): replacing methods of the movie.
- [player/ui/gui.lua](../player/ui/gui.lua): windows, buttons and lists, for the
  `gui` event.

## Safety

Plugins are not sandboxed. They can read your files and see your password go by.
Only turn on what you trust.

# Plugins

A plugin is a folder with an `init.lua`. It runs inside the player, sees the
movie, and can change what it does.

- [Using them](#using-them)
- [Writing one](#writing-one)
- [plugin](#plugin)
- [Events](#events)
- [Game: the movie](#game-the-movie)
- [Patches: replacing methods](#patches-replacing-methods)
- [Net: the connections](#net-the-connections)
- [Gui: windows and widgets](#gui-windows-and-widgets)
- [Other modules](#other-modules)
- [Errors](#errors)
- [Safety](#safety)

## Using them

Put the folder of the plugin in `data/plugins/`, beside the program. In this
repository that is `native/bin/data/plugins/`, and what you put there stays when
you build again; `./build.sh` copies to it the ones that are here.

What a plugin keeps goes to its own folder.

The Plugins menu turns each one on and off, opens the folder, and shows what
they wrote. F6 reads their files again. A new plugin starts on. The two that
come with the project start off:

- [packets](packets/init.lua) shows the messages between the movie and its
  server, and sends others.
- [inspect](inspect/init.lua) shows the class, the place and the children of the
  object under the mouse.

## Writing one

Create `data/plugins/hello/init.lua`:

```lua
plugin.title = "Hello"

local isOn = true

local function onMenu()
    isOn = not isOn
end

-- over the movie, in its coordinates
local function onDraw()
    if isOn then
        Draw.text("hello", 10, 10)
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

A plugin starts before the movie is loaded. Wait for the `movie` event to touch
its objects.

## plugin

`plugin` is the one that is running. All that it asks for ends with it: hooks,
timers, patches, listeners and items of the menu.

| Member | What it is or does |
|---|---|
| `plugin.name` | the name of its folder |
| `plugin.path` | its folder, for `Files` |
| `plugin.title` | what the menu shows, the name unless changed |
| `plugin.data` | a table that is kept in `data.json` |
| `plugin:save()` | writes `plugin.data` now; it is also written at the end |
| `plugin:on(event, fn, priority)` | calls `fn` on an event, answers the hook |
| `plugin:off(hook)` | takes a hook or a timer off |
| `plugin:after(seconds, fn)` | calls `fn` once, answers the hook |
| `plugin:every(seconds, fn)` | calls `fn` again and again, answers the hook |
| `plugin:patch(class, method, fn)` | runs `fn` instead of a method |
| `plugin:listen(object, type, fn)` | listens to an event of an object |
| `plugin:menu(text, fn)` | adds an item to the Plugins menu |
| `plugin:log(text)` | writes a line, as `print` does |

Hooks with a higher `priority` run first, 0 when not given. Among equals, the
oldest runs first.

`require("name")` runs `name.lua` of the plugin, once, when there is one, and
answers what it returns. `require("parts.list")` is `parts/list.lua`. What the
files of a plugin define as global is only theirs.

```lua
plugin.data.runs = (plugin.data.runs or 0) + 1

plugin:every(5, function()
    print("five more seconds")
end)
```

## Events

`plugin:on(name, fn)` with a name that is not in this list is an error.

A hook of an event marked "can stop" stops it by answering `false`: then it does
not happen, and the hooks after that one are not told.

### The program

| Event | `fn` gets | When |
|---|---|---|
| `update` | `dt`, in seconds | each frame of the window |
| `tick` | nothing | after each frame of the movie |
| `movie` | its object and its address | the movie started |
| `unload` | nothing | the plugin is about to end |
| `draw` | nothing | to draw over the movie, in its coordinates |
| `gui` | nothing | for windows of `Gui`, or to draw in window pixels |

### Keys and mouse

| Event | `fn` gets | Can stop |
|---|---|:-:|
| `keyDown` | the key: `a`, `return`, `left`, `f1`... | yes |
| `keyUp` | the key | no |
| `text` | what was typed | yes |
| `mouseDown` | `x`, `y` in the movie, button | yes |
| `mouseUp` | `x`, `y`, button | no |
| `mouseMove` | `x`, `y` | yes |
| `mouseWheel` | 1 for up, -1 for down | yes |

### The net

| Event | `fn` gets | Can stop |
|---|---|:-:|
| `connect` | the link, with `host` and `port` | no |
| `disconnect` | the link | no |
| `packetIn` | `{ text, link, isInjected }`, from the server | yes |
| `packetOut` | the same, to the server | yes |
| `tcpIn` | `{ bytes, link }`, any piece that comes | yes |
| `tcpOut` | the same, for what goes | yes |
| `request` | `{ url, options, body }`, an HTTP request | yes |
| `response` | `{ url, code, body }`, its answer from the net | no |

What gets a table can change it, and the movie has what is left there. In
`request`, filling `body` answers it without going to the net.

```lua
plugin:on("request", function(request)
    if request.url:find("banner", 1, true) then
        return false
    end
end)
```

## Game: the movie

The objects of the movie are tables of Lua. Read and write `object.name`, and
call `object:method(...)`, as the scripts do.

| Value of ActionScript | In Lua |
|---|---|
| `undefined` | `nil` |
| `null` | `Game.NULL` |
| `Boolean`, `String` | boolean, string |
| `Number`, `int`, `uint` | number |
| object | table |

`Game.NULL` is not `nil`, and it is true in an `if`. Compare with it.

| Function | Answers |
|---|---|
| `Game.stage()` | the `stage`, nil while there is no movie |
| `Game.root()` | the object of the movie that was opened |
| `Game.class(name)` | a class, as `"flash.display.Sprite"`, or nil |
| `Game.new(name, ...)` | `new name(...)` |
| `Game.classOf(object)` | the name of its class, nil if not an object |
| `Game.callback(fn)` | a `Function` for the scripts, from `fn(this, ...)` |
| `Game.mouse()` | `x`, `y` of the mouse on the movie |
| `Game.underMouse()` | the object a click would be for |
| `Game.toWindow(x, y)` | a point of the movie in the window |
| `Game.fromWindow(x, y)` | the other way around |

```lua
plugin:on("movie", function(root)
    local label = Game.new("flash.text.TextField")
    label.text = "added by a plugin"
    Game.stage():addChild(label)
end)
```

## Patches: replacing methods

```lua
plugin:patch("game.Avatar", "takeDamage", function(original, this, amount)
    return original(this, amount / 2)
end)
```

`fn(original, this, ...)` runs instead of the method, static or not, and answers
for it. `original(this, ...)` is what was there. The class is named with its
package. The patch waits for its class, so it can be asked before the movie
loads. With two patches on one method, the last one is called first.

## Net: the connections

These are the TCP sockets of the movie. A packet is a message of a text protocol
that ends in a zero byte, as with `XMLSocket`.

| Function | What it does |
|---|---|
| `Net.links()` | the open connections |
| `Net.current()` | the last one opened, nil for none |
| `Net.send(text, link)` | sends a message to the server |
| `Net.sendBytes(bytes, link)` | sends bytes that no hook sees |
| `Net.receive(text, link)` | gives the movie a message, as if from the server |
| `Net.split(text)` | `"%xt%zm%1%"` to `{ "xt", "zm", "1" }`, or nil |
| `Net.join(fields)` | the other way around |
| `Net.printable(text, limit)` | the text made safe to draw |

`link` is `Net.current()` when not given. `send`, `sendBytes` and `receive`
answer false when there is no connection.

## Gui: windows and widgets

Call these inside a `gui` hook. There are no objects to keep: each frame, a
function draws a widget and answers whether it was used.

```lua
local isOpen, name = true, ""

plugin:on("gui", function()
    if not isOpen then
        return
    end

    isOpen = Gui.beginWindow("Hello", 260)
    name = Gui.textInputLine("hello.name", name, "Your name")
    if Gui.button("Say it") then
        print("hello " .. name)
    end
    Gui.endWindow()
end)
```

| Function | What it does |
|---|---|
| `Gui.beginWindow(title, width, left, theme)` | false when closed |
| `Gui.endWindow()` | ends the window |
| `Gui.label(text, isFaint)` | a line of text |
| `Gui.separator(text)` | a line with the name of a group |
| `Gui.button(text, width)` | true when pressed |
| `Gui.checkbox(text, isOn)` | is it on, and did it change |
| `Gui.choice(text, options, value)` | chosen value, and did it change |
| `Gui.swatches(text, colors, value)` | chosen color, and did it change |
| `Gui.textInputLine(id, text, hint)` | the text, and was enter pressed |
| `Gui.list(id, texts, rows, selected, isFromTop)` | index pressed, or nil |
| `Gui.reveal(id, index, rows)` | scrolls a list to a line |
| `Gui.columns(shares)` | next widgets side by side, as `{ 0.5, 0.5 }` |
| `Gui.space()` | leaves a row or a column empty |
| `Gui.focus(id)` | gives the keys to a text input |
| `Gui.blur()` | gives them back |
| `Gui.overlay(text, x, y)` | text in a box over the picture |

The options of `choice` are `{ { text, value }, ... }`. The colors of
`swatches` are numbers `0xRRGGBB`. A `theme` has `window`, `title`, `frame`,
`over`, `button`, `down` and `mark`, each `{ r, g, b, a }`.

## Other modules

A plugin sees the globals of the program and all of LuaJIT. The ones that draw,
read files and talk to the machine are in [platform](../platform/), and each file
says how to use it.

| Function | What it does |
|---|---|
| `Draw.setColor(r, g, b, a)` | the color of what is drawn next, from 0 to 1 |
| `Draw.text(text, x, y)` | writes |
| `Draw.rectangle(x, y, w, h)` | a full rectangle |
| `Files.read(path)` | the text of a file, nil when there is none |
| `Files.write(path, text)` | writes a file; paths go from `data/` |
| `System.time()` | seconds, to measure with |
| `Window.size()` | the width and the height, in pixels |
| `Window.capture(fn)` | gives `fn` a picture of the window; `picture:toPng()` is its file |
| `Json.decode(text)` | JSON to a table |
| `Json.encode(value)` | a table to JSON |
| `Plugins.get(name)` | another plugin that is running, or nil |

## Errors

An error in a hook ends only that call, and is written in the Plugins window. A
hook that fails 5 times in a row is taken off. A hook never runs inside itself:
one that sends a packet on seeing a packet is not told of its own.

`EMU_TRACE=1` in the environment prints more about what the player lacks.

## Safety

Plugins are not sandboxed. They can read your files and see your password go by.

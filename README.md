## emu-lua

An experimental Flash (AVM2) player written in Lua on top of LÖVE.

    love . path/to/movie.swf
    love . https://example.com/movie.swf
    love .

With no movie, it asks for one (File > Open, or drop a file on the window). F1 hides the menu. The
options are kept in `settings.json`, in the save directory.

It ships no SWF and no third-party assets. What is downloaded is kept in the LÖVE save directory,
outside the repository. You are responsible for having the right to run what you open, including
the terms of use of the site it comes from.

What a movie keeps with `SharedObject` is written in `shared/`, in the save directory, as plain
text: that includes a password, if you ask the movie to remember it.

`EMU_TRACE=1` prints more about what is missing.

## Mods

A mod is a folder with an `init.lua` in `shared/mod/`, in the save directory. The Mods menu turns
them on and off, and F6 reloads them.

```lua
mod:on("packetIn", function(packet)  -- messages from the server; "packetOut" for the others
    print(packet.text)               -- change packet.text, or return false to drop it
end)

mod:on("draw", function()            -- over the movie
    love.graphics.print("hi", 10, 10)
end)

mod:on("keyDown", function(key)
    if key == "f2" then
        Net.send("%xt%zm%...%")      -- to the server. Net.receive sends it to the movie
    end
end)
```

`mod:patch` replaces a method of the movie, `mod:every` is a timer, and the `gui` event is where to
use `Gui`. The events are listed in [api/hooks.lua](api/hooks.lua), and the rest is in
[mod.lua](api/mod.lua), [net.lua](api/net.lua) and [game.lua](api/game.lua). `shared/mod/` in this
repository has two examples, off by default: a packet viewer and an inspector.

Mods are not sandboxed. They can read your files and see your password go by.

## License

[AGPL-3.0-only](LICENSE). Whoever distributes this program or anything based on it, or lets others
use a changed version through a network, has to give them its complete source code under the same
license. There is no other license for closed products.

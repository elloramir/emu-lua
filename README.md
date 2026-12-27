## emu-lua

An experimental Flash (AVM2) player written in Lua on top of LÖVE.

    love . path/to/movie.swf
    love . https://example.com/movie.swf
    love .

With no movie, open one with File > Open (Ctrl+O), or drop a file on the window. F1 hides the menu. The
options are kept in `settings.json`, in the save directory.

It ships no SWF and no third-party assets. What is downloaded is kept in the LÖVE save directory,
outside the repository. You are responsible for having the right to run what you open, including
the terms of use of the site it comes from.

What a movie keeps with `SharedObject` is written in `shared/`, in the save directory, as plain
text: that includes a password, if you ask the movie to remember it.

`EMU_TRACE=1` prints more about what is missing.

## Tests

The [tests](tests/) folder boots many movies offscreen, clicks all over them and
reports what the player did wrong. The last result is in
[tests/README.md](tests/README.md).

    python3 tests/scripts/generate.py

The movies go in `tests/swfs`, which is not in the repository.

## Plugins

A plugin is a folder with an `init.lua` in `plugins/`, in the save directory. The Plugins menu turns
them on and off, and F6 reloads them.

Two come with the project, off by default:

- **Packets** shows the messages between the movie and its server, and sends others.
- **Inspect** shows the class, the place and the children of the object under the mouse.

## License

[AGPL-3.0-only](LICENSE). Whoever distributes this program or anything based on it, or lets others
use a changed version through a network, has to give them its complete source code under the same
license. There is no other license for closed products.

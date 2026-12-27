<img src="emu-ico.png" alt="emu-lua icon" width="128">

## emu-lua

With no movie, open one with File > Open (Ctrl+O), or drop a file on the window. F1 hides the menu. The
options are kept in `settings.json`, in the save directory.

It ships no SWF and no third-party assets. What is downloaded is kept in the LÖVE save directory,
outside the repository. You are responsible for having the right to run what you open, including
the terms of use of the site it comes from.

What a movie keeps with `SharedObject` is written in `shared/`, in the save directory, as plain
text: that includes a password, if you ask the movie to remember it.

`EMU_TRACE=1` prints more about what is missing.

    love . path/to/movie.swf
    love . https://example.com/movie.swf
    love .

[tests](tests/) reads many SWF files and runs automated tests on them.

## Plugins

A plugin is a folder with an `init.lua` in `plugins/`, in the save directory. The Plugins menu turns
them on and off, and F6 reloads them.
How to use and write one is in [plugins](plugins/).

Two come with the project, off by default:

- **Packets** shows the messages between the movie and its server, and sends others.
- **Inspect** shows the class, the place and the children of the object under the mouse.

## Disclaimer

This project was made with LLM support. If you are against that for any reason, it is only fair to
tell you up front.

It is not a direct copy of any other project. It uses the original Flash documentation, and Ruffle as
a reference for some of the Flash implementations, but not for rendering. The rendering uses the
[earcut](https://github.com/mapbox/earcut) algorithm plus some memory optimizations that were worked out iteratively, not copied.

It is still far from Ruffle's compatibility, but we are working on it.

## License

[AGPL-3.0-only](LICENSE). Whoever distributes this program or anything based on it, or lets others
use a changed version through a network, has to give them its complete source code under the same
license. There is no other license for closed products.

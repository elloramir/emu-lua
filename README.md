<img src="emu.ico" alt="emu-lua icon" width="128">

## emu-lua

With no movie, open one with File > Open (Ctrl+O), or drop a file on the window. F1 hides the menu. The
options are kept in `data/settings.json`. All that the player writes is in `data/`, beside the program:
nothing goes to another folder of the machine.

It ships no SWF and no third-party assets. What is downloaded is kept in `data/cache/`,
that git ignores. You are responsible for having the right to run what you open, including
the terms of use of the site it comes from.

What a movie keeps with `SharedObject` is written in `data/shared/` as plain
text: that includes a password, if you ask the movie to remember it.

`EMU_TRACE=1` prints more about what is missing.

## Building

It builds on Linux, Windows (in MSYS2) and macOS. [build.sh](build.sh) lists what each one needs.

    ./build.sh                                        only builds, in native/bin
    ./build.sh --run path/to/movie.swf                and opens a movie
    ./build.sh --run https://example.com/movie.swf
    ./build.sh --pack                                 a folder to give to somebody, in native/dist

Each push to `main` also builds the three: the packages are in the Actions tab, in the Artifacts of the
run. Windows and macOS are new, and little tested.

[tests](tests/) reads many SWF files and runs automated tests on them.

## Plugins

A plugin is a folder with an `init.lua` in `data/plugins/`, beside the program. The Plugins menu turns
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

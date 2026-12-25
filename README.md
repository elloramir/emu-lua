<p align="left">
    <img src="https://i.imgur.com/dDJFyzh.png" width="150" alt="emu-lua logo">
    <h1 align="left">emu-lua</h1>
</p>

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

## License

[AGPL-3.0-only](LICENSE). Whoever distributes this program or anything based on it, or lets others
use a changed version through a network, has to give them its complete source code under the same
license. There is no other license for closed products.

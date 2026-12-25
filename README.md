# emu-lua

An experimental Flash (AVM2) player written in Lua on top of LÖVE.

    love . path/to/movie.swf
    love . https://example.com/movie.swf

It ships no SWF and no third-party assets. What is downloaded is kept in the LÖVE save directory,
outside the repository. You are responsible for having the right to run what you open, including
the terms of use of the site it comes from.

What a movie keeps with `SharedObject` is written in `shared/`, in the save directory, as plain
text: that includes a password, if you ask the movie to remember it.

`EMU_TRACE=1` prints more about what is missing.

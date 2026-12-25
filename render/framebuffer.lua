-- Copyright 2026 Elloramir.
-- SPDX-License-Identifier: AGPL-3.0-only

-- Copies a part of the canvas that is set to another one. love.graphics can not do it without
-- leaving the canvas, so OpenGL is asked to, and what it has bound is put back as love.graphics
-- left it. A framebuffer is a number of OpenGL: love.graphics makes one for each canvas.
-- References: https://registry.khronos.org/OpenGL-Refpages/gl4/html/glBlitFramebuffer.xhtml and
-- https://registry.khronos.org/OpenGL-Refpages/gl4/html/glBindFramebuffer.xhtml
Framebuffer = {}

ffi.cdef[[
void *SDL_GL_GetProcAddress(const char *name);
]]

-- the names of OpenGL for them, without the GL_
local DRAW_FRAMEBUFFER_BINDING = 0x8CA6
local READ_FRAMEBUFFER         = 0x8CA8
local DRAW_FRAMEBUFFER         = 0x8CA9
local COLOR_BUFFER_BIT         = 0x4000
local NEAREST                  = 0x2600
local SCISSOR_TEST             = 0x0C11

local answer = ffi.new("int[1]") -- where OpenGL writes what it is asked
local gl -- its functions, found at the first use: before that there may be no window

local load, libraryOfSdl, find

-- The framebuffer drawn to now. Asking OpenGL waits for all it was sent before: ask once for each
-- canvas.
function Framebuffer.current()
    gl = gl or load()
    gl.getIntegerv(DRAW_FRAMEBUFFER_BINDING, answer)
    return answer[0]
end

-- Copies a rectangle of `source`, the framebuffer that is bound, to the same place of `target`,
-- resolving its samples. Needs Framebuffer.current to have been called.
function Framebuffer.copy(source, target, x0, y0, x1, y1)
    local isScissored = love.graphics.getScissor() ~= nil
    if isScissored then
        gl.disable(SCISSOR_TEST) -- it would cut the copy
    end
    gl.bindFramebuffer(DRAW_FRAMEBUFFER, target)
    gl.blitFramebuffer(x0, y0, x1, y1, x0, y0, x1, y1, COLOR_BUFFER_BIT, NEAREST)

    -- as love.graphics left it
    gl.bindFramebuffer(DRAW_FRAMEBUFFER, source)
    gl.bindFramebuffer(READ_FRAMEBUFFER, source)
    if isScissored then
        gl.enable(SCISSOR_TEST)
    end
end

function load()
    local ok, sdl = pcall(libraryOfSdl)
    if not ok or not sdl then
        sdl = ffi.load("SDL2")
    end
    return {
        getIntegerv = find(sdl, "glGetIntegerv", "void (*)(unsigned int, int *)"),
        bindFramebuffer = find(sdl, "glBindFramebuffer", "void (*)(unsigned int, unsigned int)"),
        blitFramebuffer = find(sdl, "glBlitFramebuffer",
            "void (*)(int, int, int, int, int, int, int, int, unsigned int, unsigned int)"),
        enable = find(sdl, "glEnable", "void (*)(unsigned int)"),
        disable = find(sdl, "glDisable", "void (*)(unsigned int)"),
    }
end

-- The program itself, when SDL is linked in it. Fails when it is not: asking for a name that is not
-- there is an error.
function libraryOfSdl()
    return ffi.C.SDL_GL_GetProcAddress and ffi.C
end

function find(sdl, name, signature)
    return ffi.cast(signature, sdl.SDL_GL_GetProcAddress(name))
end

// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// The same program with no window, for the tests: OpenGL draws on the card, on a canvas of the size
// that the window would have. EMU_HEADLESS=1 in the environment asks for it.
// Reference: https://registry.khronos.org/EGL/extensions/MESA/EGL_MESA_platform_surfaceless.txt

#ifdef __linux__

#define PLATFORM_SURFACELESS 0x31DD // EGL_PLATFORM_SURFACELESS_MESA
#define FRAMES_AHEAD 2 // how many frames the card can be behind, as with a window

static EGLDisplay open_display(void);
static bool make_context(EGLDisplay display);
static GLuint make_screen(int width, int height);

static void run_headless(void) {
    EGLDisplay display = open_display();
    if (display == EGL_NO_DISPLAY || !make_context(display)) {
        fprintf(stderr, "no OpenGL without a window: error %x of EGL\n", (unsigned)eglGetError());
        exit(1);
    }
    start_gpu(make_screen(program.width, program.height));
    program.start();

    GLsync fences[FRAMES_AHEAD] = { 0 };
    int frame = 0;
    while (!was_told_to_end && !wants_to_end) {
        program.frame();
        end_gpu_frame();

        // no window sets the pace: wait until the card ends what it got FRAMES_AHEAD frames ago
        if (fences[frame]) {
            glClientWaitSync(fences[frame], GL_SYNC_FLUSH_COMMANDS_BIT, GL_TIMEOUT_IGNORED);
            glDeleteSync(fences[frame]);
        }
        fences[frame] = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
        glFlush();
        frame = (frame + 1) % FRAMES_AHEAD;
    }

    program.stop();
    close_audio();
    stop_gpu();
    eglTerminate(display);
}

static EGLDisplay open_display(void) {
    PFNEGLGETPLATFORMDISPLAYPROC get =
        (PFNEGLGETPLATFORMDISPLAYPROC)eglGetProcAddress("eglGetPlatformDisplay");
    EGLDisplay display = EGL_NO_DISPLAY;
    if (get) {
        display = get(PLATFORM_SURFACELESS, EGL_DEFAULT_DISPLAY, NULL);
    }
    if (display == EGL_NO_DISPLAY) {
        display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    }
    return eglInitialize(display, NULL, NULL) ? display : EGL_NO_DISPLAY;
}

static bool make_context(EGLDisplay display) {
    static const EGLint WANTED[] = { EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_NONE };
    static const EGLint VERSION[] = {
        EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 3,
        EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT, EGL_NONE,
    };
    EGLConfig config = NULL;
    EGLint count = 0;
    eglBindAPI(EGL_OPENGL_API);
    eglChooseConfig(display, WANTED, &config, 1, &count);
    EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT, VERSION);
    return context != EGL_NO_CONTEXT
        && eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context);
}

// A framebuffer that stands in for the one a window would have.
static GLuint make_screen(int width, int height) {
    GLuint color, framebuffer;
    glGenRenderbuffers(1, &color);
    glBindRenderbuffer(GL_RENDERBUFFER, color);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, width, height);
    glGenFramebuffers(1, &framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, color);
    return framebuffer;
}

#else

static void run_headless(void) {
    fprintf(stderr, "only on Linux it runs without a window\n");
    exit(1);
}

#endif

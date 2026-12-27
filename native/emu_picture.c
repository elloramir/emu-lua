// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// Pictures of files: JPEG, PNG, GIF, BMP and TGA to pixels, and pixels to PNG.
// References: https://github.com/nothings/stb/blob/master/stb_image.h and stb_image_write.h

#define CHANNELS 4

static void append(void *context, void *bytes, int size);

emu_block *emu_picture_decode(const void *bytes, size_t size, int *width, int *height) {
    int channels;
    uint8_t *pixels = stbi_load_from_memory(bytes, (int)size, width, height, &channels, CHANNELS);
    if (!pixels) {
        fail("could not read the picture: %s", stbi_failure_reason());
        return NULL;
    }
    return block_of(pixels, (size_t)*width * (size_t)*height * CHANNELS);
}

emu_block *emu_picture_encode_png(const void *pixels, int width, int height) {
    emu_block *out = block_of(NULL, 0);
    stbi_write_png_to_func(append, out, width, height, CHANNELS, pixels, width * CHANNELS);
    return out;
}

static void append(void *context, void *bytes, int size) {
    emu_block *out = context;
    out->bytes = realloc(out->bytes, out->size + (size_t)size);
    memcpy(out->bytes + out->size, bytes, (size_t)size);
    out->size += (size_t)size;
}

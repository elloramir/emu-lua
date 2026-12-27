// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// Letters: each one is painted once in a texture, the first time it is asked for. They are whole
// pixels apart, so a text is sharp when it is drawn at a whole x and y.
// Reference: https://github.com/nothings/stb/blob/master/stb_truetype.h

#define PAGE_SIZE 512 // pixels, the side of the texture with all the letters
#define GLYPH_COUNT 1024 // places of the table, a power of two
#define PADDING 1 // pixels between the letters

typedef struct glyph {
    int code; // of Unicode, plus one: 0 is a free place
    int index; // in the file
    int advance;
    int left, top; // from the pen, which is on the baseline, to the corner of its picture
    int width, height; // of its picture, 0 when there is nothing to draw
    int x, y; // of its picture in the page
} glyph;

struct emu_font {
    uint8_t *bytes;
    stbtt_fontinfo info;
    float scale;
    int height, baseline;
    glyph glyphs[GLYPH_COUNT];
    int glyph_count;
    uint8_t *pixels; // RGBA
    emu_texture *page;
    int x, y, row_height; // where the next letter is painted
};

static int to_pixels(const emu_font *font, int units);
static glyph *glyph_of(emu_font *font, int code);
static void paint(emu_font *font, glyph *made);
static int kerning(const emu_font *font, const glyph *before, const glyph *now);
static int next_code(const char **text, const char *end);
static int bytes_after(uint8_t first);

emu_font *emu_font_new(const void *bytes, size_t length, float size) {
    emu_font *font = calloc(1, sizeof *font);
    font->bytes = malloc(length);
    memcpy(font->bytes, bytes, length);
    if (!stbtt_InitFont(&font->info, font->bytes, 0)) {
        free(font->bytes);
        free(font);
        fail("could not read the font");
        return NULL;
    }
    font->scale = stbtt_ScaleForMappingEmToPixels(&font->info, size);
    int ascent, descent, gap; // descent is below the baseline, and negative
    stbtt_GetFontVMetrics(&font->info, &ascent, &descent, &gap);
    font->height = to_pixels(font, ascent - descent + gap);
    font->baseline = to_pixels(font, ascent);

    // all white and transparent: a letter only changes the alpha
    font->pixels = calloc(PAGE_SIZE * PAGE_SIZE, 4);
    for (int i = 0; i < PAGE_SIZE * PAGE_SIZE; i++) {
        memset(font->pixels + i * 4, 255, 3);
    }
    font->page = emu_texture_new('c', PAGE_SIZE, PAGE_SIZE, font->pixels);
    font->x = font->y = PADDING;
    return font;
}

int emu_font_height(const emu_font *font) {
    return font->height;
}

// Of the widest line.
int emu_font_width(emu_font *font, const char *text, size_t length) {
    const char *end = text + length;
    const glyph *before = NULL;
    int width = 0, widest = 0;
    while (text < end) {
        int code = next_code(&text, end);
        if (code == '\n') {
            before = NULL;
            width = 0;
            continue;
        }
        const glyph *now = glyph_of(font, code);
        width += kerning(font, before, now) + now->advance;
        widest = width > widest ? width : widest;
        before = now;
    }
    return widest;
}

void emu_draw_text(const emu_state *state, emu_font *font, const char *text, size_t length,
    float x, float y) {
    const char *end = text + length;
    const glyph *before = NULL;
    int pen = 0, line = font->baseline;
    while (text < end) {
        int code = next_code(&text, end);
        if (code == '\n') {
            before = NULL;
            pen = 0;
            line += font->height;
            continue;
        }
        const glyph *now = glyph_of(font, code);
        pen += kerning(font, before, now);
        if (now->width > 0) {
            float left = x + (float)(pen + now->left);
            float top = y + (float)(line + now->top);
            float box[4] = { left, top, left + (float)now->width, top + (float)now->height };
            float part[4] = {
                (float)now->x / PAGE_SIZE, (float)now->y / PAGE_SIZE,
                (float)(now->x + now->width) / PAGE_SIZE,
                (float)(now->y + now->height) / PAGE_SIZE,
            };
            add_quad(state, font->page, box, part);
        }
        pen += now->advance;
        before = now;
    }
}

// Units of the file -> whole pixels, the nearest.
static int to_pixels(const emu_font *font, int units) {
    return (int)floorf((float)units * font->scale + 0.5f);
}

static glyph *glyph_of(emu_font *font, int code) {
    if (font->glyph_count > GLYPH_COUNT / 2) {
        // half full, and the search gets slow: forget them all, and paint again as they are asked
        flush_quads();
        memset(font->glyphs, 0, sizeof font->glyphs);
        font->glyph_count = 0;
        font->x = font->y = PADDING;
        font->row_height = 0;
    }

    uint32_t place = (uint32_t)code % GLYPH_COUNT;
    while (font->glyphs[place].code != 0 && font->glyphs[place].code != code + 1) {
        place = (place + 1) % GLYPH_COUNT;
    }
    glyph *found = &font->glyphs[place];
    if (found->code == 0) {
        found->code = code + 1;
        font->glyph_count++;
        paint(font, found);
    }
    return found;
}

static void paint(emu_font *font, glyph *made) {
    made->index = stbtt_FindGlyphIndex(&font->info, made->code - 1);
    int advance, bearing, right, bottom;
    stbtt_GetGlyphHMetrics(&font->info, made->index, &advance, &bearing);
    stbtt_GetGlyphBitmapBox(&font->info, made->index, font->scale, font->scale,
        &made->left, &made->top, &right, &bottom);
    made->advance = to_pixels(font, advance);
    made->width = right - made->left;
    made->height = bottom - made->top;
    if (made->width <= 0 || made->height <= 0) {
        made->width = made->height = 0; // a space, for example
        return;
    }

    // find a place for it in the row, or in a new one when it does not fit
    if (font->x + made->width + PADDING > PAGE_SIZE) {
        font->x = PADDING;
        font->y += font->row_height + PADDING;
        font->row_height = 0;
    }
    if (font->y + made->height + PADDING > PAGE_SIZE) {
        made->width = made->height = 0; // the page is full
        return;
    }
    made->x = font->x;
    made->y = font->y;
    font->x += made->width + PADDING;
    font->row_height = made->height > font->row_height ? made->height : font->row_height;

    // its ink is the alpha of the page
    uint8_t *ink = malloc((size_t)(made->width * made->height));
    stbtt_MakeGlyphBitmap(&font->info, ink, made->width, made->height, made->width,
        font->scale, font->scale, made->index);
    for (int y = 0; y < made->height; y++) {
        for (int x = 0; x < made->width; x++) {
            int at = (made->y + y) * PAGE_SIZE + made->x + x;
            font->pixels[at * 4 + 3] = ink[y * made->width + x];
        }
    }
    free(ink);
    emu_texture_write(font->page, font->pixels, PAGE_SIZE);
}

static int kerning(const emu_font *font, const glyph *before, const glyph *now) {
    if (!before) {
        return 0;
    }
    int units = stbtt_GetGlyphKernAdvance(&font->info, before->index, now->index);
    return to_pixels(font, units);
}

// The next character of UTF-8, and moves `text` past it. A byte that only continues a character, or
// one whose character is cut by the end, is a '?'. Nothing else is checked.
// https://www.rfc-editor.org/rfc/rfc3629#section-3
static int next_code(const char **text, const char *end) {
    const uint8_t *at = (const uint8_t *)*text;
    int more = bytes_after(at[0]);
    if (more <= 0 || end - *text <= more) {
        *text += 1;
        return more == 0 ? at[0] : '?';
    }

    // the more bytes follow, the fewer bits the first has for the character; the others have 6
    int code = at[0] & (0x3F >> more);
    for (int i = 1; i <= more; i++) {
        code = code << 6 | (at[i] & 0x3F);
    }
    *text += more + 1;
    return code;
}

// How many bytes of the same character follow the first, -1 when it can not be a first one.
static int bytes_after(uint8_t first) {
    if (first < 0x80) {
        return 0;
    }
    if (first < 0xC0) {
        return -1;
    }
    if (first < 0xE0) {
        return 1;
    }
    return first < 0xF0 ? 2 : 3;
}

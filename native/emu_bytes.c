// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// Memory with owners, compression and digests.
// References: https://github.com/ebiggers/libdeflate/blob/master/libdeflate.h,
// https://www.rfc-editor.org/rfc/rfc1321 (MD5) and https://www.rfc-editor.org/rfc/rfc3174 (SHA-1)

#define LEVEL 6 // of 1 to 12
#define FIRST_GUESS 4 // times the packed size, when nobody knows the size of what comes out
#define MOST_BYTES ((size_t)1 << 31)
#define LZ4_HEADER 4 // bytes before the data, with the size of what comes out

// A compressor takes some hundred KB to make: each thread keeps its own.
static _Thread_local struct libdeflate_compressor *compressor;
static _Thread_local struct libdeflate_decompressor *decompressor;

static emu_block *block_of(void *bytes, size_t size);
static emu_block *pack_lz4(const void *bytes, size_t size);
static emu_block *unpack_lz4(const void *bytes, size_t size);
static void digest(const void *bytes, size_t size, int is_sha1, uint8_t *out);
static void md5_round(uint32_t *state, const uint8_t *chunk);
static void sha1_round(uint32_t *state, const uint8_t *chunk);

emu_block *emu_block_new(size_t size) {
    void *bytes = calloc(1, size ? size : 1);
    if (!bytes) {
        fail("not enough memory for %zu bytes", size);
        return NULL;
    }
    return block_of(bytes, size);
}

void emu_block_keep(emu_block *block) {
    __atomic_add_fetch(&block->owners, 1, __ATOMIC_RELAXED);
}

void emu_block_free(emu_block *block) {
    if (__atomic_sub_fetch(&block->owners, 1, __ATOMIC_ACQ_REL) == 0) {
        free(block->bytes);
        free(block);
    }
}

// A block around `bytes`, which came from malloc and are freed with it.
static emu_block *block_of(void *bytes, size_t size) {
    emu_block *block = malloc(sizeof *block);
    block->bytes = bytes;
    block->size = size;
    block->owners = 1;
    return block;
}

emu_block *emu_compress(int format, const void *bytes, size_t size) {
    if (format == 'l') {
        return pack_lz4(bytes, size);
    }

    if (!compressor) {
        compressor = libdeflate_alloc_compressor(LEVEL);
    }
    size_t bound = libdeflate_zlib_compress_bound(compressor, size);
    uint8_t *out = bound < PTRDIFF_MAX ? malloc(bound) : NULL;
    if (!compressor || !out) {
        fail("no memory to compress");
        return NULL;
    }
    size_t packed = format == 'd'
        ? libdeflate_deflate_compress(compressor, bytes, size, out, bound)
        : libdeflate_zlib_compress(compressor, bytes, size, out, bound);
    return block_of(realloc(out, packed), packed);
}

// libdeflate needs room for the whole result from the start. When the guess is too small, this
// tries again with twice as much.
emu_block *emu_decompress(int format, const void *bytes, size_t size, size_t expected) {
    if (format == 'l') {
        return unpack_lz4(bytes, size);
    }

    if (!decompressor) {
        decompressor = libdeflate_alloc_decompressor();
    }
    size_t room = expected ? expected : size * FIRST_GUESS + 64;
    while (room <= MOST_BYTES) {
        uint8_t *out = malloc(room);
        size_t used = 0, count = 0;
        enum libdeflate_result result = format == 'd'
            ? libdeflate_deflate_decompress_ex(decompressor, bytes, size, out, room, &used, &count)
            : libdeflate_zlib_decompress_ex(decompressor, bytes, size, out, room, &used, &count);
        if (result == LIBDEFLATE_SUCCESS) {
            return block_of(count < room ? realloc(out, count ? count : 1) : out, count);
        }
        free(out);
        if (result != LIBDEFLATE_INSUFFICIENT_SPACE) {
            break;
        }
        room *= 2;
    }
    fail("damaged compressed data");
    return NULL;
}

static emu_block *pack_lz4(const void *bytes, size_t size) {
    int bound = LZ4_compressBound((int)size);
    uint8_t *out = malloc((size_t)bound + LZ4_HEADER);
    uint32_t whole = (uint32_t)size;
    memcpy(out, &whole, LZ4_HEADER);
    int packed = LZ4_compress_default(bytes, (char *)out + LZ4_HEADER, (int)size, bound);
    size_t total = (size_t)packed + LZ4_HEADER;
    return block_of(realloc(out, total), total);
}

static emu_block *unpack_lz4(const void *bytes, size_t size) {
    uint32_t whole = 0;
    if (size < LZ4_HEADER) {
        fail("damaged lz4 data");
        return NULL;
    }
    memcpy(&whole, bytes, LZ4_HEADER);
    uint8_t *out = malloc(whole ? whole : 1);
    int count = LZ4_decompress_safe((const char *)bytes + LZ4_HEADER, (char *)out,
        (int)(size - LZ4_HEADER), (int)whole);
    if (count != (int)whole) {
        free(out);
        fail("damaged lz4 data");
        return NULL;
    }
    return block_of(out, whole);
}

void emu_md5(const void *bytes, size_t size, uint8_t *out) {
    digest(bytes, size, 0, out);
}

void emu_sha1(const void *bytes, size_t size, uint8_t *out) {
    digest(bytes, size, 1, out);
}

// MD5 and SHA-1 both read chunks of 64 bytes, and after the data comes a 1 bit, zeros and the count
// of bits. They differ in the round, and in the order of the bytes of a number: MD5 writes the low
// one first, and SHA-1 the high one.
static void digest(const void *bytes, size_t size, int is_sha1, uint8_t *out) {
    uint32_t state[5] = { 0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0 };
    void (*round)(uint32_t *, const uint8_t *) = is_sha1 ? sha1_round : md5_round;
    const uint8_t *data = bytes;

    // the whole chunks
    size_t whole = size / 64 * 64;
    for (size_t at = 0; at < whole; at += 64) {
        round(state, data + at);
    }

    // what is left, with its end: the count takes 8 bytes, and may need one more chunk
    uint8_t tail[128] = { 0 };
    size_t left = size - whole;
    if (left) {
        memcpy(tail, data + whole, left);
    }
    tail[left] = 0x80;
    size_t end = left < 56 ? 64 : 128;
    uint64_t bits = (uint64_t)size * 8;
    for (int i = 0; i < 8; i++) {
        size_t at = is_sha1 ? end - 1 - i : end - 8 + i;
        tail[at] = (uint8_t)(bits >> (8 * i));
    }
    for (size_t at = 0; at < end; at += 64) {
        round(state, tail + at);
    }

    // the state is the digest
    int length = is_sha1 ? 20 : 16;
    for (int i = 0; i < length; i++) {
        int shift = is_sha1 ? 24 - 8 * (i % 4) : 8 * (i % 4);
        out[i] = (uint8_t)(state[i / 4] >> shift);
    }
}

static uint32_t rotate(uint32_t value, int by) {
    return value << by | value >> (32 - by);
}

static void md5_round(uint32_t *state, const uint8_t *chunk) {
    static const int SHIFTS[4][4] = {
        { 7, 12, 17, 22 }, { 5, 9, 14, 20 }, { 4, 11, 16, 23 }, { 6, 10, 15, 21 },
    };
    // floor(2^32 * abs(sin(i + 1)))
    static const uint32_t SINES[64] = {
        0xD76AA478, 0xE8C7B756, 0x242070DB, 0xC1BDCEEE,
        0xF57C0FAF, 0x4787C62A, 0xA8304613, 0xFD469501,
        0x698098D8, 0x8B44F7AF, 0xFFFF5BB1, 0x895CD7BE,
        0x6B901122, 0xFD987193, 0xA679438E, 0x49B40821,
        0xF61E2562, 0xC040B340, 0x265E5A51, 0xE9B6C7AA,
        0xD62F105D, 0x02441453, 0xD8A1E681, 0xE7D3FBC8,
        0x21E1CDE6, 0xC33707D6, 0xF4D50D87, 0x455A14ED,
        0xA9E3E905, 0xFCEFA3F8, 0x676F02D9, 0x8D2A4C8A,
        0xFFFA3942, 0x8771F681, 0x6D9D6122, 0xFDE5380C,
        0xA4BEEA44, 0x4BDECFA9, 0xF6BB4B60, 0xBEBFBC70,
        0x289B7EC6, 0xEAA127FA, 0xD4EF3085, 0x04881D05,
        0xD9D4D039, 0xE6DB99E5, 0x1FA27CF8, 0xC4AC5665,
        0xF4292244, 0x432AFF97, 0xAB9423A7, 0xFC93A039,
        0x655B59C3, 0x8F0CCC92, 0xFFEFF47D, 0x85845DD1,
        0x6FA87E4F, 0xFE2CE6E0, 0xA3014314, 0x4E0811A1,
        0xF7537E82, 0xBD3AF235, 0x2AD7D2BB, 0xEB86D391,
    };
    uint32_t words[16];
    memcpy(words, chunk, 64); // the machine has the low byte first too
    uint32_t a = state[0], b = state[1], c = state[2], d = state[3];
    for (int i = 0; i < 64; i++) {
        uint32_t mix;
        int word;
        if (i < 16) {
            mix = (b & c) | (~b & d);
            word = i;
        } else if (i < 32) {
            mix = (d & b) | (~d & c);
            word = (5 * i + 1) % 16;
        } else if (i < 48) {
            mix = b ^ c ^ d;
            word = (3 * i + 5) % 16;
        } else {
            mix = c ^ (b | ~d);
            word = 7 * i % 16;
        }
        uint32_t next = b + rotate(a + mix + SINES[i] + words[word], SHIFTS[i / 16][i % 4]);
        a = d;
        d = c;
        c = b;
        b = next;
    }
    state[0] += a;
    state[1] += b;
    state[2] += c;
    state[3] += d;
}

static void sha1_round(uint32_t *state, const uint8_t *chunk) {
    uint32_t words[80];
    for (int i = 0; i < 16; i++) {
        words[i] = (uint32_t)chunk[i * 4] << 24 | (uint32_t)chunk[i * 4 + 1] << 16
            | (uint32_t)chunk[i * 4 + 2] << 8 | chunk[i * 4 + 3];
    }
    for (int i = 16; i < 80; i++) {
        words[i] = rotate(words[i - 3] ^ words[i - 8] ^ words[i - 14] ^ words[i - 16], 1);
    }
    uint32_t a = state[0], b = state[1], c = state[2], d = state[3], e = state[4];
    for (int i = 0; i < 80; i++) {
        uint32_t mix, constant;
        if (i < 20) {
            mix = (b & c) | (~b & d);
            constant = 0x5A827999;
        } else if (i < 40) {
            mix = b ^ c ^ d;
            constant = 0x6ED9EBA1;
        } else if (i < 60) {
            mix = (b & c) | (b & d) | (c & d);
            constant = 0x8F1BBCDC;
        } else {
            mix = b ^ c ^ d;
            constant = 0xCA62C1D6;
        }
        uint32_t next = rotate(a, 5) + mix + e + constant + words[i];
        e = d;
        d = c;
        c = rotate(b, 30);
        b = a;
        a = next;
    }
    state[0] += a;
    state[1] += b;
    state[2] += c;
    state[3] += d;
    state[4] += e;
}

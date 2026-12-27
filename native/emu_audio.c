// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// The mixer: adds up the voices that play, each at its own rate, for the device of sokol_audio.
// Without a device (none in the machine, or a program nobody sees) the voices still go on with the
// clock, as movies wait for their sounds to end.
//
// The device calls `mix` from a thread of its own, so `audio_lock` guards every voice and the list.
// Reference: https://github.com/floooh/sokol/blob/master/sokol_audio.h

#define DEVICE_RATE 44100 // frames per second
#define DEVICE_CHANNELS 2
#define DEVICE_FRAMES 1024 // asked for at a time: 23 ms

struct emu_sound {
    int16_t *samples; // frame after frame, and in each frame one sample per channel
    int64_t frames;
    int rate, channels;
    int owners;
};

struct emu_voice {
    emu_voice *next; // in the list of the ones that play
    emu_sound *sound;
    double position; // in frames of the sound
    float volume;
    bool is_playing;
};

static pthread_mutex_t audio_lock = PTHREAD_MUTEX_INITIALIZER;
static emu_voice *voices; // the list of the ones that play
static bool is_audio_open, has_device;
static int device_rate = DEVICE_RATE;
static double silent_time; // the moment the voices have reached, when there is no device

static void open_audio(void);
static void go_on_in_silence(void);
static void mix(float *out, int frames, int channels);
static bool mix_voice(emu_voice *voice, float *out, int frames, int channels);
static float curve_between(float a, float b, float c, float d, float t);
static float sample_at(const emu_sound *sound, int64_t frame, int channel);
static emu_sound *sound_of(int16_t *samples, int64_t frames, int rate, int channels);
static void stop_voice(emu_voice *voice);

// `bits` is 8 (from 0 to 255) or 16.
emu_sound *emu_sound_new(const void *bytes, size_t size, int rate, int bits, int channels) {
    if (rate <= 0 || channels <= 0 || (bits != 8 && bits != 16)) {
        fail("unknown kind of sound");
        return NULL;
    }
    size_t count = size / (size_t)(bits / 8);
    int16_t *samples = malloc((count ? count : 1) * sizeof *samples);
    if (bits == 16) {
        memcpy(samples, bytes, count * sizeof *samples);
    } else {
        const uint8_t *source = bytes;
        for (size_t i = 0; i < count; i++) {
            samples[i] = (int16_t)((source[i] - 128) * 256);
        }
    }
    return sound_of(samples, (int64_t)(count / (size_t)channels), rate, channels);
}

emu_sound *emu_sound_decode_mp3(const void *bytes, size_t size) {
    drmp3_config config;
    drmp3_uint64 frames;
    int16_t *samples = drmp3_open_memory_and_read_pcm_frames_s16(bytes, size, &config, &frames,
        NULL);
    if (!samples) {
        fail("could not read the mp3");
        return NULL;
    }
    return sound_of(samples, (int64_t)frames, (int)config.sampleRate, (int)config.channels);
}

double emu_sound_duration(const emu_sound *sound) {
    return (double)sound->frames / sound->rate;
}

// The samples stay while a voice still uses them.
void emu_sound_free(emu_sound *sound) {
    if (__atomic_sub_fetch(&sound->owners, 1, __ATOMIC_ACQ_REL) == 0) {
        free(sound->samples);
        free(sound);
    }
}

emu_voice *emu_voice_new(emu_sound *sound) {
    open_audio();
    emu_voice *voice = calloc(1, sizeof *voice);
    __atomic_add_fetch(&sound->owners, 1, __ATOMIC_RELAXED);
    voice->sound = sound;
    voice->volume = 1;
    return voice;
}

void emu_voice_play(emu_voice *voice) {
    go_on_in_silence(); // first the others catch up: this voice starts now, not back then
    pthread_mutex_lock(&audio_lock);
    if (!voice->is_playing) {
        voice->is_playing = true;
        voice->next = voices;
        voices = voice;
    }
    pthread_mutex_unlock(&audio_lock);
}

int emu_voice_is_playing(emu_voice *voice) {
    go_on_in_silence();
    pthread_mutex_lock(&audio_lock);
    int is_playing = voice->is_playing;
    pthread_mutex_unlock(&audio_lock);
    return is_playing;
}

void emu_voice_seek(emu_voice *voice, double seconds) {
    pthread_mutex_lock(&audio_lock);
    voice->position = seconds * voice->sound->rate;
    pthread_mutex_unlock(&audio_lock);
}

double emu_voice_tell(emu_voice *voice) {
    go_on_in_silence();
    pthread_mutex_lock(&audio_lock);
    double seconds = voice->position / voice->sound->rate;
    pthread_mutex_unlock(&audio_lock);
    return seconds;
}

void emu_voice_set_volume(emu_voice *voice, float volume) {
    pthread_mutex_lock(&audio_lock);
    voice->volume = volume;
    pthread_mutex_unlock(&audio_lock);
}

void emu_voice_free(emu_voice *voice) {
    pthread_mutex_lock(&audio_lock);
    stop_voice(voice);
    pthread_mutex_unlock(&audio_lock);
    emu_sound_free(voice->sound);
    free(voice);
}

static void close_audio(void) {
    if (has_device) {
        saudio_shutdown();
        has_device = false;
    }
}

static void open_audio(void) {
    if (is_audio_open) {
        return;
    }
    is_audio_open = true;
    if (!is_headless()) {
        saudio_setup(&(saudio_desc){
            .sample_rate = DEVICE_RATE,
            .num_channels = DEVICE_CHANNELS,
            .buffer_frames = DEVICE_FRAMES,
            .stream_cb = mix,
            .logger.func = slog_func,
        });
        has_device = saudio_isvalid();
    }
    if (has_device) {
        device_rate = saudio_sample_rate();
    }
    silent_time = emu_time();
}

// Without a device nobody calls `mix`, so whoever asks about a voice first makes up for the time
// that went by. `silent_time` moves by whole frames, for the rest of one not to be lost.
static void go_on_in_silence(void) {
    if (has_device) {
        return;
    }
    double now = emu_time();
    int frames = (int)((now - silent_time) * device_rate);
    if (frames > 0) {
        silent_time += (double)frames / device_rate;
        mix(NULL, frames, DEVICE_CHANNELS);
    }
}

// Fills `out`, which can be NULL for the voices to go on with nobody hearing them.
static void mix(float *out, int frames, int channels) {
    if (out) {
        memset(out, 0, (size_t)frames * (size_t)channels * sizeof *out);
    }
    pthread_mutex_lock(&audio_lock);
    emu_voice *voice = voices;
    while (voice) {
        emu_voice *next = voice->next;
        if (!mix_voice(voice, out, frames, channels)) {
            stop_voice(voice);
            voice->position = 0; // to play again from the start
        }
        voice = next;
    }
    pthread_mutex_unlock(&audio_lock);
}

// Adds a voice to `out`. False when it got to its end.
static bool mix_voice(emu_voice *voice, float *out, int frames, int channels) {
    const emu_sound *sound = voice->sound;
    double step = (double)sound->rate / device_rate;
    double position = voice->position;
    voice->position += step * frames;
    bool goes_on = voice->position < (double)sound->frames;
    if (!out || voice->volume <= 0) {
        return goes_on;
    }

    for (int i = 0; i < frames && position < (double)sound->frames; i++) {
        int64_t at = (int64_t)position;
        float t = (float)(position - (double)at);
        for (int channel = 0; channel < channels; channel++) {
            int from = channel < sound->channels ? channel : 0; // mono goes to both sides
            float a = sample_at(sound, at - 1, from);
            float b = sample_at(sound, at, from);
            float c = sample_at(sound, at + 1, from);
            float d = sample_at(sound, at + 2, from);
            out[i * channels + channel] += curve_between(a, b, c, d, t) * voice->volume;
        }
        position += step;
    }
    return goes_on;
}

// The value at `t`, from 0 at b to 1 at c, of a smooth curve through four samples in a row.
// https://en.wikipedia.org/wiki/Cubic_Hermite_spline#Catmull-Rom_spline
static float curve_between(float a, float b, float c, float d, float t) {
    float linear = c - a;
    float square = 2 * a - 5 * b + 4 * c - d;
    float cube = 3 * (b - c) + d - a;
    return b + 0.5f * t * (linear + t * (square + t * cube));
}

static float sample_at(const emu_sound *sound, int64_t frame, int channel) {
    if (frame < 0 || frame >= sound->frames) {
        return 0;
    }
    return sound->samples[frame * sound->channels + channel] / 32768.0f;
}

static emu_sound *sound_of(int16_t *samples, int64_t frames, int rate, int channels) {
    emu_sound *sound = malloc(sizeof *sound);
    *sound = (emu_sound){
        .samples = samples,
        .frames = frames,
        .rate = rate,
        .channels = channels,
        .owners = 1,
    };
    return sound;
}

// Takes a voice out of the list, if it is there. The caller holds audio_lock.
static void stop_voice(emu_voice *voice) {
    emu_voice **link = &voices;
    while (*link && *link != voice) {
        link = &(*link)->next;
    }
    if (*link) {
        *link = voice->next;
    }
    voice->is_playing = false;
}

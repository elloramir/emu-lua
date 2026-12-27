// Copyright 2026 Elloramir.
// SPDX-License-Identifier: AGPL-3.0-only

// Channels: how the threads talk. The threads themselves are of the program, which has the Lua they
// run (emu_lua.c).
// Reference: https://man7.org/linux/man-pages/man3/pthread_cond_wait.3p.html

typedef struct message {
    struct message *next;
    emu_block *block;
} message;

struct emu_channel {
    pthread_mutex_t lock;
    pthread_cond_t came;
    message *first, *last;
};

static emu_block *take(emu_channel *channel);

emu_channel *emu_channel_new(void) {
    emu_channel *channel = calloc(1, sizeof *channel);
    pthread_mutex_init(&channel->lock, NULL);
    pthread_cond_init(&channel->came, NULL);
    return channel;
}

void emu_channel_push(emu_channel *channel, const void *bytes, size_t size) {
    message *added = malloc(sizeof *added);
    void *copy = malloc(size ? size : 1);
    memcpy(copy, bytes, size);
    added->block = block_of(copy, size);
    added->next = NULL;

    pthread_mutex_lock(&channel->lock);
    if (channel->last) {
        channel->last->next = added;
    } else {
        __atomic_store_n(&channel->first, added, __ATOMIC_RELEASE);
    }
    channel->last = added;
    pthread_cond_signal(&channel->came);
    pthread_mutex_unlock(&channel->lock);
}

// It is asked every frame, and nearly always there is nothing: that needs no lock.
emu_block *emu_channel_pop(emu_channel *channel) {
    if (!__atomic_load_n(&channel->first, __ATOMIC_ACQUIRE)) {
        return NULL;
    }
    pthread_mutex_lock(&channel->lock);
    emu_block *block = take(channel);
    pthread_mutex_unlock(&channel->lock);
    return block;
}

emu_block *emu_channel_wait(emu_channel *channel) {
    pthread_mutex_lock(&channel->lock);
    while (!channel->first) {
        pthread_cond_wait(&channel->came, &channel->lock);
    }
    emu_block *block = take(channel);
    pthread_mutex_unlock(&channel->lock);
    return block;
}

void emu_channel_clear(emu_channel *channel) {
    emu_block *block = emu_channel_pop(channel);
    while (block) {
        emu_block_free(block);
        block = emu_channel_pop(channel);
    }
}

// With the lock. NULL when there is none.
static emu_block *take(emu_channel *channel) {
    message *taken = channel->first;
    if (!taken) {
        return NULL;
    }
    __atomic_store_n(&channel->first, taken->next, __ATOMIC_RELEASE);
    if (!taken->next) {
        channel->last = NULL;
    }
    emu_block *block = taken->block;
    free(taken);
    return block;
}

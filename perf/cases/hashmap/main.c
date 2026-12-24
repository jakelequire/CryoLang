#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

/* C has no hash map of its own: a small open-addressing one that grows from empty. */
typedef struct {
    int64_t key;
    int64_t value;
    int64_t used;
} Slot;

typedef struct {
    Slot *slots;
    size_t capacity;
    size_t length;
} Map;

static size_t hash(int64_t key) {
    uint64_t x = (uint64_t)key;
    x ^= x >> 32;
    x *= 0x9E3779B97F4A7C15ull;
    x ^= x >> 29;
    return (size_t)x;
}

static Slot *find(Slot *slots, size_t capacity, int64_t key) {
    size_t index = hash(key) & (capacity - 1);
    while (slots[index].used && slots[index].key != key) {
        index = (index + 1) & (capacity - 1);
    }
    return &slots[index];
}

static void grow(Map *map) {
    size_t capacity = map->capacity ? map->capacity * 2 : 16;
    Slot *slots = calloc(capacity, sizeof(Slot));
    if (!slots) {
        abort();
    }
    for (size_t i = 0; i < map->capacity; i++) {
        if (map->slots[i].used) {
            *find(slots, capacity, map->slots[i].key) = map->slots[i];
        }
    }
    free(map->slots);
    map->slots = slots;
    map->capacity = capacity;
}

static int64_t *get_or_insert(Map *map, int64_t key) {
    if ((map->length + 1) * 4 > map->capacity * 3) {
        grow(map);
    }
    Slot *slot = find(map->slots, map->capacity, key);
    if (!slot->used) {
        slot->used = 1;
        slot->key = key;
        slot->value = 0;
        map->length++;
    }
    return &slot->value;
}

int main(void) {
    const int64_t operations = 5000000, key_space = 1000000;
    Map counts = {0};
    int64_t seed = 42;
    for (int64_t i = 0; i < operations; i++) {
        seed = seed * 48271 % 2147483647;
        *get_or_insert(&counts, seed % key_space) += 1;
    }
    int64_t checksum = 0;
    for (int64_t k = 0; k < key_space; k++) {
        const Slot *slot = find(counts.slots, counts.capacity, k);
        if (slot->used) {
            checksum += slot->value * k;
        }
    }
    printf("%zu %" PRId64 "\n", counts.length, checksum);
    free(counts.slots);
    return 0;
}

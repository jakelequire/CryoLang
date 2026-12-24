#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static int compare(const void *a, const void *b) {
    int64_t x = *(const int64_t *)a, y = *(const int64_t *)b;
    return (x > y) - (x < y);
}

int main(void) {
    const size_t count = 8000000;
    int64_t *values = malloc(count * sizeof(int64_t));
    if (!values) {
        return 1;
    }
    int64_t seed = 42;
    for (size_t i = 0; i < count; i++) {
        seed = seed * 48271 % 2147483647;
        values[i] = seed;
    }
    qsort(values, count, sizeof(int64_t), compare);
    int64_t checksum = 0;
    for (size_t k = 0; k < count; k += 1000) {
        checksum += values[k];
    }
    printf("%" PRId64 " %" PRId64 " %" PRId64 "\n", values[0], values[count - 1], checksum);
    free(values);
    return 0;
}

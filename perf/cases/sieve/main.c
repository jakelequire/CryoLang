#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void) {
    const size_t limit = 50000000;
    uint8_t *flags = malloc(limit + 1);
    if (!flags) {
        return 1;
    }
    memset(flags, 1, limit + 1);
    flags[0] = 0;
    flags[1] = 0;
    for (size_t i = 2; i * i <= limit; i++) {
        if (flags[i] == 1) {
            for (size_t j = i * i; j <= limit; j += i) {
                flags[j] = 0;
            }
        }
    }
    int64_t count = 0;
    for (size_t k = 0; k <= limit; k++) {
        if (flags[k] == 1) {
            count++;
        }
    }
    printf("%" PRId64 "\n", count);
    free(flags);
    return 0;
}

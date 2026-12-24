#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    char *data;
    size_t length;
    size_t capacity;
} Text;

static void append(Text *text, const char *bytes, size_t count) {
    if (text->length + count + 1 > text->capacity) {
        size_t capacity = text->capacity ? text->capacity * 2 : 64;
        while (capacity < text->length + count + 1) {
            capacity *= 2;
        }
        text->data = realloc(text->data, capacity);
        if (!text->data) {
            abort();
        }
        text->capacity = capacity;
    }
    memcpy(text->data + text->length, bytes, count);
    text->length += count;
    text->data[text->length] = '\0';
}

int main(void) {
    const int64_t count = 5000000;
    Text text = {0};
    char digits[32];
    for (int64_t i = 0; i < count; i++) {
        if (i > 0) {
            append(&text, ",", 1);
        }
        int written = snprintf(digits, sizeof digits, "%" PRId64, i);
        append(&text, digits, (size_t)written);
    }
    int64_t sum = 0, parts = 0;
    const char *cursor = text.data;
    for (;;) {
        char *end;
        sum += strtoll(cursor, &end, 10);
        parts++;
        if (*end != ',') {
            break;
        }
        cursor = end + 1;
    }
    printf("%zu %" PRId64 " %" PRId64 "\n", text.length, parts, sum);
    free(text.data);
    return 0;
}

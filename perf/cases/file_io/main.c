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

static char *read_all(const char *path, size_t *length) {
    FILE *file = fopen(path, "rb");
    if (!file) {
        abort();
    }
    fseek(file, 0, SEEK_END);
    long size = ftell(file);
    fseek(file, 0, SEEK_SET);
    char *data = malloc((size_t)size + 1);
    if (!data || fread(data, 1, (size_t)size, file) != (size_t)size) {
        abort();
    }
    data[size] = '\0';
    fclose(file);
    *length = (size_t)size;
    return data;
}

int main(void) {
    const int64_t lines = 2000000;
    int64_t total = 0;
    char line[48];
    for (int64_t round = 0; round < 3; round++) {
        Text text = {0};
        for (int64_t i = 0; i < lines; i++) {
            int written = snprintf(line, sizeof line, "line %" PRId64 "\n", i + round);
            append(&text, line, (size_t)written);
        }
        FILE *file = fopen("bench_io.txt", "wb");
        if (!file || fwrite(text.data, 1, text.length, file) != text.length || fclose(file) != 0) {
            return 1;
        }
        free(text.data);
        size_t length;
        char *content = read_all("bench_io.txt", &length);
        const char *cursor = content, *end = content + length;
        while (cursor < end) {
            const char *newline = memchr(cursor, '\n', (size_t)(end - cursor));
            if (!newline) {
                newline = end;
            }
            total += strtoll(cursor + 5, NULL, 10);
            cursor = newline + 1;
        }
        free(content);
    }
    remove("bench_io.txt");
    printf("%" PRId64 "\n", total);
    return 0;
}

#include "lists.h"

int total(const int values[], int count) {
    int sum = 0;
    for (int i = 0; i < count; i++) sum += values[i];
    return sum;
}

int last_letters(int count, const char *const words[]) {
    int sum = 0;
    for (int i = 0; i < count; i++) {
        const char *letter = words[i];
        while (letter[1]) letter++;
        sum += *letter - 'a';
    }
    return sum;
}

void double_each(int count, int values[count]) {
    for (int i = 0; i < count; i++) values[i] *= 2;
}

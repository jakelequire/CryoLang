#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>

int main(void) {
    const int64_t width = 1200, height = 1200, max_iterations = 300;
    int64_t inside = 0;
    for (int64_t y = 0; y < height; y++) {
        double ci = (double)y * 2.0 / (double)height - 1.0;
        for (int64_t x = 0; x < width; x++) {
            double cr = (double)x * 3.0 / (double)width - 2.0;
            double zr = 0.0, zi = 0.0;
            int64_t i = 0;
            while (i < max_iterations && zr * zr + zi * zi <= 4.0) {
                double t = zr * zr - zi * zi + cr;
                zi = 2.0 * zr * zi + ci;
                zr = t;
                i++;
            }
            if (i == max_iterations) {
                inside++;
            }
        }
    }
    printf("%" PRId64 "\n", inside);
    return 0;
}

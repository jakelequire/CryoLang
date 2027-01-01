#include "gauge.h"
#include <complex.h>
#include <stdio.h>
#include <stdlib.h>

int gauge_has_glibc(void) {
#ifdef __GLIBC__
    return 1;
#else
    return 0;
#endif
}

double gauge_square(double value) {
    double complex number = value * (1.0 + 0.5 * I);
    char text[64];
    snprintf(text, sizeof text, "%.3f", creal(number * number));
    return strtod(text, NULL);
}

off_t gauge_far(void) { return (off_t)1 << 40; }

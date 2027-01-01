#include <stddef.h>
#include <sys/types.h>

/* 1 where the C library is glibc, which says so in its headers. */
int gauge_has_glibc(void);
/* The square of value (1 + i / 2), its real part written and read again. */
double gauge_square(double value);
off_t gauge_far(void);

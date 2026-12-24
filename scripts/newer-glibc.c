/*
 * Functions of glibc that LLVM's and libstdc++'s archives call and the oldest
 * glibc the Linux release runs on (OLDEST_GLIBC in build-release.sh) does not
 * have.  build-release.sh links them into the shipped programs that hold those
 * archives, which would otherwise not start on a system older than the one
 * they were built on.
 *
 * Each `__isoc23_` function is what glibc 2.38 calls `strtol` and its like by
 * from C23 on, where a number may also be written in binary (`0b101`); the
 * older functions, called here, read every other number the same.  Compiled
 * as C11, `strtol` is the older one whatever glibc the headers are of.
 */

#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/random.h>

#define HIDDEN __attribute__((visibility("hidden")))

HIDDEN uint32_t arc4random(void)
{
    uint32_t value;
    while (getrandom(&value, sizeof value, 0) != (ssize_t)sizeof value) { }
    return value;
}

HIDDEN long __isoc23_strtol(const char *text, char **end, int base)
{
    return strtol(text, end, base);
}

HIDDEN long long __isoc23_strtoll(const char *text, char **end, int base)
{
    return strtoll(text, end, base);
}

HIDDEN unsigned long __isoc23_strtoul(const char *text, char **end, int base)
{
    return strtoul(text, end, base);
}

HIDDEN unsigned long long __isoc23_strtoull(const char *text, char **end, int base)
{
    return strtoull(text, end, base);
}

HIDDEN int __isoc23_sscanf(const char *text, const char *format, ...)
{
    va_list arguments;
    va_start(arguments, format);
    int read = vsscanf(text, format, arguments);
    va_end(arguments);
    return read;
}

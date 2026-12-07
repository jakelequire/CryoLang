/* Prototypes of C library functions, written over types of this header so
   that each signature names a record or an enum the import does not emit. */

struct Bytes { unsigned char first; };

enum Sign { MINUS_SEVEN = -7 };

int memcmp(const struct Bytes *left, const struct Bytes *right, unsigned long long count);
int abs(enum Sign value);

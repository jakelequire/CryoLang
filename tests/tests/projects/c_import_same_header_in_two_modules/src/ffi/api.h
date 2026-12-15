/* Declared here rather than taken from <stdlib.h> and <stdio.h>, so this
 * header is bound on its own: a record returned by value, and a pointer to
 * a record the header leaves opaque. */
typedef struct quotient { int quot; int rem; } quotient;
quotient div(int numer, int denom);

typedef struct stream stream;
int fflush(stream *s);

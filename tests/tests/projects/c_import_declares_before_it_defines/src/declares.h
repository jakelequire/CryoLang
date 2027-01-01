#ifndef DECLARES_H
#define DECLARES_H

/* Named first, as <signal.h> does with pthread_attr_t, and defined later. */
typedef union attribute attribute;
enum color;
typedef enum color color;
union attribute { long size; char bytes[56]; };
enum color { RED = 3, GREEN };
struct user { attribute *attribute; enum color color; };

/* Never defined. */
typedef union hidden hidden;
enum unseen;
hidden *find_hidden(enum unseen *by);

/* Unsigned where the compiler of the target makes it so, as EPOLL_EVENTS. */
enum EVENTS { IN = 1, EDGE = 1u << 31 };
#define IN IN
enum ALL { NONE = 0, EVERY = 0xffffffffffffffffULL };
enum NUMBERS { LOW = -5, HIGH = 7, AGAIN = -5 };
#define ALIAS HIGH
enum { NO_NAME_BELOW = -1, NO_NAME = 2 };

typedef enum { FIRST = 3, SECOND } known;
struct holder {
    enum { OFF, ON } state;
    enum inner { DEEP = 2 } inside;
    known known;
    union { enum NUMBERS number; struct holder *next; };
    int after;
};

#endif

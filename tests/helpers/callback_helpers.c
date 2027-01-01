// C that calls back into Cryo, and that keeps memory of its own, for the
// projects `calls_c_and_back` and `calls_c_with_every_struct_shape`, and the
// two that interpret them.  In the same archive as abi_helpers.c, but not in
// the same file: this one starts threads, and so includes the host's own
// headers.

#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <pthread.h>
#endif

// ----- Structs by value, each passed in another way -------------------------

typedef struct Three   { uint8_t a, b, c; } Three;
typedef struct Floats  { float x, y, z; } Floats;
typedef struct Mixed   { int64_t n; double d; } Mixed;
typedef struct Large   { int64_t a, b, c; } Large;

Three  callback_turn_three(Three v)            { Three r = { v.c, v.a, v.b }; return r; }
Floats callback_turn_floats(Floats v)          { Floats r = { v.z, v.x, v.y }; return r; }
Mixed  callback_change_mixed(int32_t k, Mixed v) { Mixed r = { v.n + k, v.d * 2 }; return r; }
Large  callback_turn_large(Large v, int32_t k) { Large r = { v.c, v.b, v.a + k }; return r; }

// ----- Structs of every size a processor passes in its own way ---------------
//
// Each `shape_NAME` gives back what it is given, changed, and `shape_back_NAME`
// has `f` do so.

typedef struct Five    { uint8_t at[5]; } Five;
typedef struct Twelve  { int32_t a, b, c; } Twelve;
typedef struct Singles { float a, b, c, d; } Singles;
typedef struct Doubles { double a, b, c, d; } Doubles;
typedef struct Forty   { int64_t a, b, c, d, e; } Forty;

Five    shape_five(Five v)       { for (int i = 0; i < 5; i++) v.at[i] += i; return v; }
Twelve  shape_twelve(Twelve v)   { Twelve r = { v.c, v.a, v.b }; return r; }
Singles shape_singles(Singles v) { Singles r = { v.d, v.c, v.b, v.a }; return r; }
Doubles shape_doubles(Doubles v) { Doubles r = { v.d, v.c, v.b, v.a }; return r; }
Forty   shape_forty(Forty v)     { Forty r = { v.e, v.d, v.c, v.b, v.a }; return r; }

Five    shape_back_five(Five (*f)(Five), Five v)             { return f(v); }
Twelve  shape_back_twelve(Twelve (*f)(Twelve), Twelve v)     { return f(v); }
Singles shape_back_singles(Singles (*f)(Singles), Singles v) { return f(v); }
Doubles shape_back_doubles(Doubles (*f)(Doubles), Doubles v) { return f(v); }
// Two at once: what is taken of the second must not reach into the first.
Doubles shape_back_two(Doubles (*f)(Doubles, Doubles), Doubles v, Doubles w) { return f(v, w); }
Forty   shape_back_forty(Forty (*f)(Forty), Forty v)         { return f(v); }

// Write over the struct given: C may, as what it is given is its own.
int64_t shape_written_over(Forty v) {
    Forty *volatile own = &v;
    own->a = -1; own->e = -5;
    return v.a + v.b + v.c + v.d + v.e;
}

// More than the registers hold, so that structs are passed on the stack.
int64_t shape_on_the_stack(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e, int64_t f, int64_t g,
                           Twelve h, Five i, Singles j, Doubles k, Singles l, uint8_t m, Twelve n) {
    return a + b + c + d + e + f + g + h.a * 10 + h.c * 100 + i.at[4] * 1000 + (int64_t)(j.d + k.d + l.d) * 10000
         + m * 1000000 + (int64_t)(n.b + n.c) * 1000000000;
}

// ----- Calls back -----------------------------------------------------------

int64_t callback_with_mixed(int64_t (*f)(Mixed, int32_t)) { Mixed v = { 40, 2.0 }; return f(v, 3); }
int64_t callback_for_mixed(Mixed (*f)(int64_t))           { Mixed v = f(5); return v.n + (int64_t)v.d; }
int64_t callback_with_large(int64_t (*f)(Large, float, double)) { Large v = { 1, 2, 3 }; return f(v, 0.5f, 0.25); }
int64_t callback_for_large(Large (*f)(int64_t))           { Large v = f(7); return v.a * 100 + v.b * 10 + v.c; }

typedef int64_t (*Told)(void *, int64_t);

// Call `f` once for each number below `count`, each call inside the last.
int64_t callback_nested(Told f, void *data, int64_t count) {
    return count == 0 ? 0 : f(data, count) + callback_nested(f, data, count - 1);
}

// Calls that nest `count` deep in C alone, each with a KiB of the stack that it writes to.
int64_t callback_descend(int64_t count) {
    volatile char held[1024];
    held[count % 1024] = 1;
    return count == 0 ? 0 : callback_descend(count - 1) + held[count % 1024];
}

typedef struct Job { Told f; void *data; int64_t given, got; } Job;

#ifdef _WIN32
typedef HANDLE Thread;
static DWORD WINAPI run(void *p) { Job *j = p; j->got = j->f(j->data, j->given); return 0; }
static void start(Thread *t, Job *j) { *t = CreateThread(0, 0, run, j, 0, 0); }
static void finish(Thread t) { WaitForSingleObject(t, INFINITE); CloseHandle(t); }
#else
typedef pthread_t Thread;
static void *run(void *p) { Job *j = p; j->got = j->f(j->data, j->given); return 0; }
static void start(Thread *t, Job *j) { pthread_create(t, 0, run, j); }
static void finish(Thread t) { pthread_join(t, 0); }
#endif

// Call `f` on four threads of C's at once: the sum of what they answer.
int64_t callback_on_threads(Told f, void *data) {
    Job jobs[4]; Thread threads[4]; int64_t sum = 0;
    for (int i = 0; i < 4; i++) { Job j = { f, data, i + 1, 0 }; jobs[i] = j; start(&threads[i], &jobs[i]); }
    for (int i = 0; i < 4; i++) { finish(threads[i]); sum += jobs[i].got; }
    return sum;
}

// ----- Memory ---------------------------------------------------------------

typedef struct Node { struct Node *next; int64_t value; char name[8]; } Node;

int32_t callback_counter = 5;

int32_t callback_read_counter(void) { return callback_counter; }

// A list of `count` nodes in C's own memory.
Node *callback_make_list(int64_t count) {
    Node *first = 0;
    for (int64_t i = count; i > 0; i--) {
        Node *made = malloc(sizeof(Node));
        made->next = first; made->value = i * i; memcpy(made->name, "node", 5);
        first = made;
    }
    return first;
}

int64_t callback_sum_list(const Node *first) {
    int64_t sum = 0;
    for (; first; first = first->next) sum += first->value;
    return sum;
}

// Fill in what the caller made, and point it at itself.
void callback_fill(Node *made) { made->next = made; made->value = 77; memcpy(made->name, "filled", 7); }

// What only C knows the inside of.
typedef struct Opaque { Told f; void *data; } Opaque;
Opaque *callback_open(Told f, void *data) { Opaque *o = malloc(sizeof(Opaque)); o->f = f; o->data = data; return o; }
int64_t callback_tell(Opaque *o, int64_t n) { return o->f(o->data, n); }
void    callback_close(Opaque *o) { free(o); }

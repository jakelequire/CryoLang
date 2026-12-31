// C that calls back into Cryo, and that keeps memory of its own, for the
// projects `calls_c_and_back` and `interpret_calls_c_and_back`.  In the same
// archive as abi_helpers.c, but not in the same file: this one starts threads,
// and so includes the host's own headers.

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

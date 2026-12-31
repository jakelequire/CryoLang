# The interpreter

`cryo interpret [file|directory]` runs a Cryo program without generating
code. It runs the program's **MIR**, the graph of basic blocks the compiler
builds of every body and generates code from, on a machine with an explicit
memory model. It is a configuration of CryoSmith's corpus check (DESIGN.md
section 9, item 12): a program it runs and a compiled build print the same
`cryosmith-hash` line, or something between MIR and the executable is wrong.

Comparing `-O0` with `-O2` cannot see a mistake both levels make. The
interpreter sees three classes of them:

- **a miscompile shared by every optimisation level** - wrong IR made of
  right MIR, before LLVM's passes run;
- **a pass over MIR that changes the program** - the same program runs from
  its MIR before the passes and after them, and must do the same;
- **ownership and aliasing errors** - a read after a move, a double drop, a
  use after `free`, a value never released - which a compiled program may
  survive silently, whether the compiler decided them or the standard
  library did.

It also checks CryoSmith's own guarantees: a generated program that reads an
uninitialised value is refused by the interpreter even where a compiled build
happens to print a hash.

What it cannot see is MIR that was built wrong from the start: the build and
the interpreter then do the same wrong thing. A pinned corpus is what sees
that (section 9): the hash and the releases written beside each seed are the
program's meaning, whatever the compiler makes of it now.

It is many times slower than a compiled build, since every access is checked.

## 1. Where it lives

The interpreter is a module of the compiler, `compiler/src/compiler/interpret/`
(namespace `compiler::interpret`), reached by the command `cryo interpret`.
It is part of the compiler because the program it needs exists only inside
the compiler, and a second front end would be a second set of name and type
rules to drift.

The command builds the program as `cryo check` does, through the same
multi-module project driver, with the standard library loaded and
type-checked from source, in a compile mode of its own,
`CompileMode::Interpret`:

```
parse -> resolve names -> lower to HIR -> declare -> type-check bodies
      -> build THIR -> build MIR, check moves and borrows
      -> decide releases, lower `async` -> [interpret main]
```

`interpret/machine.cryo` is the **machine**: the memory of section 4, the
operators, the casts and the functions of section 6. `threads.cryo` runs the
program's threads by turns and keeps its clock, `locks.cryo` its locks, and
`system.cryo` is the operating system it calls. `mir_interpreter.cryo`
finds the body a call runs, a global's first value and a release's
destructor. `translation.cryo` turns a body into the **code** of section 5
(`code.cryo`) the first time it is called, `homes.cryo` says which of its
locals need memory, and `execution.cryo` runs the code on the calls of
`call_stack.cryo`.

A generic body runs at the types a use of it gives: each set of them is an
instance of its own (`MirInstance`), as it is in a build.

### 1.1 The phase it runs

A program runs from the MIR in which every release is decided and `async`
functions are lowered, before any pass optimizes it: nothing the program
does has been removed from it, so nothing it does wrong goes unseen.

`--mir-phase=` names another phase, for work on the compiler:

- `built` - as each body is first made. A release there is of whatever its
  place still holds, which the interpreter finds out from its own memory as
  it runs, where the compiler decides it afterwards from what it knows of
  each path. A program that releases other values at `built` than later has
  a release decided wrongly. `await` is not lowered yet, and is not covered;
- `elaborated` - the phase above;
- `optimized` - after the passes a build that generates code runs.
  `--skip-mir-pass=<name>,...` leaves passes out, here and in a build: where
  a program runs wrongly only at `optimized`, the pass whose absence mends
  it is the one at fault.

What MIR writes out it also decides: a division by zero, a shift by the
width and an index out of range are its checks, which panic as a compiled
program's do (exit 101). A panic unwinds through MIR's cleanup blocks, so
`catch_unwind` runs. A program built without the standard library allocates
with its own `__cryo_alloc` and `__cryo_dealloc` where it defines them, and a
`![weak]` function another module defines too runs that definition, as it does
after a link.

### 1.2 The command

```
cryo interpret [file|directory] [--mir-phase=built|elaborated|optimized] [--skip-mir-pass=NAME,...] [--stdlib PATH] [--no-std] [--target TRIPLE] [--step-limit N] [--fixed-random] [-- ARGUMENT...]
```

A directory, the current one where none is given, stands for the project
whose `cryoconfig` is in it or above it, with its dependencies and the C
libraries its `[link]` sections name; of a project with several executables
the last runs, as under `cryo run`.

What follows `--` is the program's: `env::args()` gives it after the
program's name, and nothing of it is read as an option here.

What the program writes is written as it writes it. The exit code
is the program's own (what `main` returns) when it runs to its end; a
refusal by the front end exits 1, as `cryo check` does; anything the
interpreter itself reports exits with a code of its own (section 7).

## 2. What it reads from the compiler

Everything the interpreter knows about a name comes from the MIR it runs,
where the resolver's and the type checker's answers stand in place of what
the source wrote. It never looks a spelling up, never adds a finder, and
never branches on a name.

| question | answered by |
|---|---|
| which binding a name reads | the place's local, by its number in the body, or the global a constant names |
| which function a call runs | the call's callee, read at the instance's types (`MirInstance::callee`) |
| which field a member access reads | the place's `Field` projection |
| which function a trait object calls | the table of the object's type, as a build lays it out, at the slot the call names |
| what type a value has | the type of the local, constant or place, settled at the instance's types |
| whether a callee is an intrinsic | the kind its registration put on the entry |
| where a value is released | a `Drop` of its place |

If something the interpreter needs is not in MIR, it is not reconstructed
from text: the construct is reported as not covered (section 7).

## 3. Values

A value is one of:

- **an integer** - its bits and its type (width 8 to 128, signed or not);
  every arithmetic result is reduced to its type's width at the operation
  that produced it, never later;
- **a float** - an `f32` or `f64` value by IEEE 754, each literal, cast and
  `+ - * / %` rounded once, to nearest with ties to even, at its own type (an
  `f32` held widened to `f64`, which holds it exactly, and narrowed back to
  compute); comparisons by IEEE order, where no number equals anything; a
  cast to an integer truncates toward zero, and one whose truncated value
  lies outside the integer type, or of no number, is not covered;
- **a boolean**;
- **unit**;
- **an aggregate** - a struct's, tuple's, fixed array's, union's or enum's
  bytes, laid out as in memory (section 4), what is known of each byte
  beside it;
- **an address** - a number, and the allocation it was made from (section
  4); references and raw pointers are both addresses, and a
  reference's validity is checked where it is read - except a reference
  to the slice item (`&Slice<T>`), which holds the slice's own two words,
  its first element's address and its length (docs/cryo.md section 2.3):
  it is laid out and read as the slice itself, `&` of a slice gives those
  two words where they lie, and a slice method's receiver is them;
- **a function** and **a closure that captures nothing** - an address that
  stands for the declaration-index entry or the body a call through it
  runs, and holds no bytes; a closure that captures is an aggregate, the
  struct the type checker made for it, holding each capture by copy or, for
  a capture by reference, its address;
- **a trait object** - an address, and one that stands for the table of the
  type of the value there.

The width of `usize` and `isize` is the target's, read from the target the
build was given.

## 4. Places and memory

Every value lives in a tracked **place**. A place is a slot in an
**allocation**:

- each local and parameter of a running call is an allocation of its own,
  made when the declaration runs and ended when its scope ends, but for one
  no address can lead to, which needs none (section 5);
- each module-level variable is an allocation made, and initialised in
  declaration order, before `main` runs; one of the standard library's is
  made when it is first reached, and a second thread that reaches it then
  waits for its value;
- each string literal's bytes are a read-only allocation, ending in a zero
  byte;
- each block a program obtains from the allocator machine rule (section 6)
  is a heap allocation of the size it asked for, ended by `free`; for more
  bytes than the host has memory for, `malloc` answers null.

An allocation is **bytes**, laid out as code generation lays them out: how
many a value takes, where each member of a struct, a tuple or a variant's
payload lies, and what an enum's tag is are type lowering's answers
(compiler/docs/abi.md), the ones code is generated from. So a pointer cast
to another type reads and writes the bytes a compiled program would, whole
or in part, aligned or not.

Beside its value each byte has a **mark**: it is **uninitialised**, it
**holds a value**, or it is **moved-from**; and a byte of an address says
which byte of it it is. Copying bytes copies their marks, so the space
between a struct's members, which holds nothing, is copied without
complaint and refused where something reads it as a value.

Every read and write checks, and reports a violation (section 7) on:

- an access to an ended allocation (a dangling reference or pointer, a
  use after `free`);
- an address outside its allocation, or in none;
- a read of an uninitialised byte;
- a read of a moved-from byte;
- a write to a string literal's bytes;
- `free` of an address that is not the start of a live heap block, or of
  one already freed.

At exit every heap block must have been freed, but for those a module-level
variable leads to: the language never releases such a variable, so a block
it holds, directly or through other blocks, is still in use. Any other block
still live is a **leak** and a violation: this is how the interpreter judges
the standard library's reference counting without trusting it (section 6).
A variable leads to a block by an address into it, or by an integer that is
one, whole at a multiple of eight bytes.

### 4.1 Memory of C's

What a C function answers may be the address of memory that is not the
program's: a block of C's own allocator, a stream, a variable. Nothing is
known of it but what the host says, that it is there and may be read or
written. A read of it finds whatever bytes are there, all of them holding
something, and an access to memory the host does not have is a violation, as
one to an address in no allocation is before the program has called C.
`free` and `realloc` of such an address are C's own.

What C does with the program's memory is not seen either. From the call on,
the bytes of each allocation an argument leads to count as holding
something, whether C wrote them or not: those an address among the arguments
points into, and those the addresses there point into, as far as their types
say that they are addresses. A leak of C's own is not reported.

### 4.2 An address as an integer

An address is a number, as in a compiled program: a cast to an integer gives
it, every operation on that integer is the integer's own, and a cast back
gives the address again.

**Where storage lies.** The interpreter takes one range of the host's
addresses before a run and puts every allocation in it. The range is asked
for at the same place on every host, and what is taken from it follows only
from what the program allocates and ends, so an address is the same number
in every run. It is not the number a compiled build has, which differs
between `-O0` and `-O2`, between hosts and between runs: a program whose
output depends on where its values lie is not one two configurations agree
on, and CryoSmith writes none.

What a program can rely on holds here as it does compiled: two addresses in
one allocation are their distance apart, an address is as aligned as its
type says, no two live allocations overlap, and null is zero. One thing
holds here that a compiled program cannot rely on: the end of an allocation
is never the start of another.

**The allocation an address was made from.** An address keeps it through
arithmetic, and through memory while its eight bytes stay together. That
is what refuses a step out of one allocation into the next, and a use of
storage that ended after something else took its place, both of which are
plain numbers to a compiled program. An integer keeps no allocation: one
cast to an address is of whichever live allocation it is in, or at the end
of, when it is cast. An address in none is a value like any other (a
system's handle may be one), and refused where something reads or writes
through it.

## 5. Execution

A call makes a frame: storage for each local of the body, the parameters
given their arguments. A local whose storage the body starts and ends
(`StorageLive`, `StorageDead`) has it between the two, and a use outside them
is a violation; any other has it throughout. The blocks run from the first,
each instruction reading its operands before it writes its result, until one
returns or a panic leaves the frame, whose storage then ends. Calls nested
more than 4096 deep are a violation, so a recursion that does not end stops
the run.

**Code.** A body of MIR is translated once at the types it runs at, when it
is first called, into a row of instructions of one size over **registers**:
what the body alone decides - where a member lies, how a value is read, which
function is called, what a constant is - is decided then. MIR is what is
translated, at whichever phase is run, and nothing is made faster by leaving
a check of the memory out. Each instruction the program runs often is done
whole in one loop where nothing is wrong, on registers and on memory it
checks itself; whatever else it meets, a fault among them, it leaves to one
function that does the instruction by the rules of the machine.

A number, a truth or an address held in a local that nothing takes the
address of, and that every path gives a value before it reads it, is in a
register. Any other local, every aggregate among them, is in memory. A read
of a local that may not hold a value is therefore always a read of memory,
which refuses it.

**Calls.** The registers of a thread's calls lie one after another in a stack
of their own, where a call writes its arguments where the called body reads
them, so a call the program makes takes nothing of the host's stack. Only a
call that no instruction makes does: C's calls back, the first value of a
global, a thread's start, a signal's function. A thread takes 1 GB of
addresses for that stack. A Linux host that limits or counts what may be
written to, and has not twice that left, gives it memory only as such calls
nest: at least 64 MB below each, for what C does until the next
(`deep_thread.cryo`).

Before `main` the library is told of the program's arguments - its own name,
the path of its source, and those given after `--` - and of the environment
the interpreter was started in, and the program's
module-level variables whose values are computed are computed: a module's
after those of the modules it depends on, each module's as declared. One of
the standard library's is computed when it is first reached.

**Moves.** A `move` of a place leaves its cells moved-from, so a later read
of them is a violation, whatever the compiler's own move check said. Reading
a place that holds nothing by a move is one too.

**Releases.** A `Drop` runs the body the compiler makes for releasing the
type, which calls the type's own `drop` and then releases its parts, and
leaves the place moved-from. Where the releases are decided, a place that
does not hold its whole value when it is released is a violation; at `built`
the interpreter releases the value where all of it is there, else the parts
that are.

**Panics.** A failed check, `panic` and a trap stop the run where they
stand. A panic goes on in the cleanup block the instruction names, where one
is named, and to the caller at its end; one raised while another unwinds, or
in a build that does not unwind, ends the program at once.

### 5.1 Calls of C

A foreign function with no rule (section 6) is C's own, called in the
interpreter's process with each value passed as compiled code passes it: a
struct by value goes in the registers or on the stack that the target's C
rules say, by the classifier code generation uses.

**Where it is found.** A project that names libraries in `[link]` has them
linked by the C compiler that links the project, with the same flags, into a
shared library made for the run and removed after it, and each name is
looked up there. Any other program finds its names in the system's libraries
that every program is linked with, and has the library made for a name they
do not hold. A name found nowhere is not covered, with what the linker said.

**Calls back.** The address of a function of the program may be called by C:
the bytes there are machine code that enters the interpreter. A panic that
leaves the function leaves C's frames too, with nothing of C's run, and goes
on in the frame that called C. A thread C started may call the program: it
is a thread of the program from then on, with thread-local variables of its
own. A panic no frame of the program catches there ends the program.

**Signals.** On Windows the function a program gives `signal` or
`SetConsoleCtrlHandler` is called back like any other. A POSIX host sends a
signal in the middle of whatever a thread does, where nothing can be
interpreted, so what it calls only notes the signal, and a thread of the
interpreter's calls the program's function for each one noted
(`signals.cryo`). The function is therefore on a thread of its own, between
two instructions of the others, and has run by the time a call of C that the
signal cut short, or that sent it, gives its result.

**The process.** It is not the program's: one run, of a whole program or of
one function (`MirInterpreter::run_program`, `run_function`), leaves it as it
was, and another may follow (`process.cryo`). A program that ends its process
ends its run instead: by `exit`, by `_exit` and its like, by `abort`, by a
signal it sends itself that nothing handles. `cryo interpret` then ends in
that way itself. What the program gave `atexit` is called by the interpreter
when `main` has returned, when `exit` is called and after a panic nothing
catches. How the signals it handled were handled before, the current
directory and the environment are put back at the end. A process the program
makes with `fork` is the program's own, and ends when the program does there.
C code that itself ends the process, or a fault in it, is not kept from doing
so.

**What is not covered:** a function that handles a fault (`SIGSEGV`,
`SIGBUS`, `SIGFPE`, `SIGILL`) or that asks where the signal came from
(`SA_SIGINFO`), `longjmp`, and
the POSIX thread calls with no rule, since the interpreter's threads and
locks are its own; a function of variable arguments called from C; and a
program interpreted for another target than the compiler's own, which calls
no C at all. A block of the program's that C itself frees is C's to refuse:
the program must free what it allocated.

### 5.2 Threads and time

**One runs at a time.** Each thread of the program has a thread of the host,
for its stack, and exactly one of them runs. Its turn passes to the next in
line where it waits, where it gives way (`thread::yield_now`), and after 10
000 steps, at the next place where steps are counted. The order depends on nothing outside the program, so a run goes
the same way every time, on every host, unless it draws random bytes
(`--fixed-random` holds those too): a program that comes out right only in
some orders is seen in one of them, and always the same one. A statement of
MIR is never cut in two, and what one thread writes the others see at once,
whatever memory order is named: a missing `Acquire` goes unseen.

**Waiting.** A thread waits for a lock, a condition, a barrier, another
thread's end or a time. A lock's own bytes hold who has it, so a lock used
after its storage ended, or before it was made, is a violation as any other
access is; so are a lock taken again by the thread that holds it, and one
let go of by a thread that does not. Where every thread waits and none for a
time, the program would wait for good: a violation, `a deadlock`.

**Steps** are the statements of MIR and what ends its blocks. They are counted
before they are taken, for a block and those only it leads to at once, so the
step limit stops a run at the start of such a stretch; a check that fails
gives back the steps after it.

**The clock is the run's own.** A step takes ten nanoseconds of it, and
where every thread waits it goes at once to the first time one of them waits
for: a program that sleeps for an hour takes no time to run, and two sleeps
end in the order of their times. It starts at the time of day the run
started at.

**While a thread is in C** its turn is free. A call that ends within a
millisecond changes no order, since the thread takes its turn again; one
that lasts lets the next in line run meanwhile. Time then passes as the
host's does, since only the host knows when the call ends, and the order of
the threads depends on it. A program whose functions the host may call at any
time, because it handles a signal or has been called on a thread C started,
runs on the host's time from then on: a wait of a minute takes the minute,
since something may come before it is over.

**While a thread waits for the host.** The asynchronous executor waits on a
completion port or an `epoll`, which are the interpreter's own (section 6).
Once something of the host's is watched there, a socket or a pipe, only the
host knows when the wait ends: the thread waits in a queue of the host's
beside the interpreter's (`host_queue.cryo`), the next in line has its turn
at once, and time passes as the host's does. What another thread of the
program posts ends that wait too. A program that watches nothing of the
host's keeps the run's own clock and order.

**The end.** The program ends when `main` returns, wherever its other
threads stand; what they had allocated is then no leak, since they had not
finished with it. A violation, or a panic that is not caught, on any thread
ends the program with that report. A panic a thread's end catches is
reported as a compiled program reports it, without the name of the function.
The program is told of four processors on every host.

## 6. The machine

Every function with a body is interpreted, the standard library's included:
`wrapping_add` runs its body (`this + other` at its type), `fmt::println`
runs its body down to the C library call that writes the bytes, and `Rc`
counts with its own code. A function with no body is the **machine**, and
the machine is exactly two kinds of declaration:

- **intrinsics**, identified by the `IntrinsicKind` the compiler registered
  on the declaration-index entry: `malloc`, `realloc` and `free` act on
  heap allocations (section 4); `size_of`/`align_of` answer from the
  type's layout (section 4); the bit operations (byte swaps,
  population and zero counts, rotations) compute their result by the
  definitions `stdlib/core/intrinsics.cryo` gives them; the atomics read and
  write as any other access does (one thread runs at a time, section 5.2);
  `panic` ends the run as a program panic (section 7);
  `location` builds the `Location` of the call: its file, line and column
  and the function it is in, or those of the call that entered the
  outermost `![caller_location]` function around it;
- **foreign functions** and the runtime's, the declarations of an `extern` block, identified
  by the C symbol they bind - a fact of the boundary, not a spelling in
  Cryo: `memcpy`, `memmove`, `memset`, `memcmp` and `strlen` act on bytes;
  `printf` and `putchar` write to standard output (the subset of
  `printf` conversions the standard library's print path uses: `%.*s`,
  `%c`, `%s`, `%d`, `%u`, `%llu`, and C's own `printf` the rest); the
  operating system's random sources (`SystemFunction036`,
  `getrandom`) are the host's, since a key or the name of a temporary file
  must be one nobody else has. With `--fixed-random`, and in a run for
  another target, which cannot ask the host, they are a fixed stream of
  bytes; the calls that start and
  join threads, take locks and tell the time do what section 5.2 says,
  Windows' and POSIX's each by its own documentation; and the objects the asynchronous executor
  waits on (a completion port, an `epoll`, an `eventfd`) are the
  interpreter's own, which take the host's sockets, pipes and files to watch
  (section 5.2) and which no other call can be given. `fork` leaves the new process the thread
  that called it alone.

A machine rule is small and written against the C or LLVM definition of the
operation, never against the compiler's lowering of it. A foreign function
with no rule is called (section 5.1): files, sockets, the console and other
processes are the host's.

**Why the library is interpreted rather than given rules.** A rule per
library function would need an identity for each - `println`, `Box::new` -
and the only identities the compiler has for declarations it reasons about
are language items, which `println` is not; recognising one any other way
is looking a spelling up. Interpreting the library needs no identity beyond
the C boundary, keeps one set of rules (the language's), and checks the
library as strictly as the program: a `clone` that counts twice leaves the
block alive at exit (a leak), and one that forgets to count frees it while
a handle still points at it (a read of an ended allocation). What that
does not check is a library function whose every result is wrong in the same
way at every call, such as a `strong_count` that answers one more than the
count: the interpreter and the build both run it. The standard library's own
tests and the pinned hashes are what see it.

## 7. What it reports

The interpreter writes one line to standard error for anything it reports,
and exits with its code:

| exit | line | meaning |
|---|---|---|
| main's value | (none) | ran to the end |
| 1 | the front end's diagnostics | the front end refused the program |
| 101 | `interpret: panic: <message> at <file>:<line>:<column>` | the program panicked, as a compiled build would |
| 70 | `interpret: violation: <what> at <file>:<line>:<column>` | the program broke a rule of section 4 or 5: undefined or spec-forbidden behaviour, a value the compiler releases or moves wrongly, or an interpreter defect |
| 71 | `interpret: not covered: <construct> at <file>:<line>:<column>` | the program uses a construct the interpreter does not run yet |
| 72 | `interpret: step limit reached` | the program ran more steps than `--step-limit`; without it there is no limit |

The line of a panic is followed by one for each call that led to it, as in the
report of a compiled program (docs/cryo.md section 26.3), in the same words and
with the same names, macros included:

    interpret: panic: called Option::unwrap() on a None value at main.cryo:4:12
        called from Shapes::first at main.cryo:9
        called from Shapes::main at main.cryo:14

What the program itself reports of a panic it caught, such as one that ended a
thread, has them too. A panic raised while another unwinds is reported after
that one, as `interpret: panic while unwinding: ...`. The calls are known at
every phase of the MIR and whatever the profile, so they are shown where a
release build without debug information leaves them out.

A violation is a finding about the program or the compiler, not a refusal: CryoSmith promises programs that never commit one.

## 8. Coverage

Every construct the language has runs, `async` functions, trait objects,
closures and unwinding included, and the standard library runs through its
own bodies. What stops a run as not covered is what lies past the machine:

- the calls of C that section 5.1 leaves out;
- a handle or a descriptor of the interpreter's own given to a call with no
  rule;
- inline assembly;
- a cast to an integer of a float whose value lies outside the integer's type.

The corpus check reports such a program as not covered, never as agreeing.
Every program CryoSmith writes at its default options and at `--swarm` runs.

## 9. The corpus check's comparisons

`cryogate corpus-check --interpret` adds the interpreter to the comparison
as six configurations on the runner it shares with `smith-diff` (CryoGate's
`smith/run/programs.cryo`): each seed is built at `-O0` and `-O2` as before
and also run with `cryo interpret --mir-phase=built` and with `cryo interpret
--mir-phase=optimized`, the two ends of what the compiler does to MIR. A
third is the interpreter at work inside a build: CryoSmith writes the program
once more with `--compile-time`, so that its whole work is one call with `#`,
the compiler builds that at `-O0`, and the run prints the hash the compiler
came to. This is the check of the rule that a function gives the same value
while compiling as in the program. The fourth interprets nothing and is
asked for with the rest: the program written once more with `--macros`, built
at `-O0` and run. What its calls expand to is the usual program, so it checks
the expansion as the third checks the interpreter. The fifth builds what
`cryo expand` prints of that program, at `-O0`. The sixth is the program
written once more with `--modules`, over several files that import from one
another, built at `-O2` and run: it checks what a compiler does across
modules, from finding a name to optimizing a call. The
builds are judged first, exactly as without `--interpret`; a seed whose
builds pass then passes when each of the six prints the same line and
exits 0, and the releases agree (below). `smith-diff --interpret` puts the
same six among its others, `cryo interpret` with a step limit and the builds
with their time limit, since a program that does not end is a finding there, and its verdict leaves a not-covered configuration
out of the comparison.

**The releases.** A hash says nothing of where a value is released, so the
`-O0` build and both interpretations run with `--trace-releases`, which
writes a line to standard error as the program enters each function of its
own, `[trace] enter <function> <file>:<line>`, and one for each destructor
run by a release those functions make, of a value or of a part of one,
`[trace] release <type>`. The three must write the same lines in the same
order, and where they part the seed fails, named by the first line that
differs. The interpretations run with `--fixed-random`, so they never vary;
a build that walks a hash map releases in an order of its own each time, so
where it writes the same lines as the interpretations in another order it is
run up to twenty times more, and its order is judged only if every run keeps
it. The builds with macros, expanded and over several modules are compared the
same way, their traces and the interpretations' with every function entered
left unnamed and every type named without its module: a line of source, a
closure's number and the module a type is in are of the program's text,
which these change. The option is an instrument for work on the compiler,
left out of the command line's help.

**The pinned releases.** Three runs that agree may all follow one release
that MIR was built with in the wrong place. A pinned corpus therefore holds,
beside each seed's hash, what its release trace comes to: the number of its
lines and a digest of them. A seed whose trace comes to anything else fails.
The digest says that a release moved and not which: run the compiler that
pinned the corpus and the one under test on the program with `cryo interpret
--fixed-random --trace-releases`, and compare the two traces. A change that is meant to
move a release re-pins the corpus (`make smith-corpus-pin`) and says why.

The interpretations' verdict for a seed is one of: **agrees**, **disagrees**
(a different hash or other releases, which fails the seed and names which
side differs), a **violation**, a **panic** or a **step limit** (each fails
the seed), or **not covered** - which does not fail the seed but is never
counted as agreement: the summary line counts the seeds interpreted and the
seeds not covered, each by its construct, so a corpus the interpreter skipped
entirely reads as `0 interpreted`, never as a pass. A pinned corpus
(`--expect`, verify's `smith` gate, and `--pin`, which writes one) is the
exception: there a seed the interpreter does not cover fails, so the pinned
seeds are interpreted whole.

Without `--interpret` the check's report is the same bytes as before the
interpreter existed.

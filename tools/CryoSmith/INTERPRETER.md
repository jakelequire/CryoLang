# The interpreter

`cryo interpret <file>` runs a Cryo program without generating code. It runs
the program's **MIR**, the graph of basic blocks the compiler builds of every
body and generates code from, on a machine with an explicit memory model. It
is a configuration of CryoSmith's corpus check (DESIGN.md section 9, item
12): a program it runs and a compiled build print the same `cryosmith-hash`
line, or something between MIR and the executable is wrong.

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

It is slow - two orders of magnitude behind a compiled build - which suits
the small programs CryoSmith writes.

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
operators, the casts and the functions of section 6. `mir_interpreter.cryo`
finds the body a call runs, a global's first value and a release's
destructor, and `mir_frame.cryo` does what each MIR instruction says.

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
cryo interpret <file> [--mir-phase=built|elaborated|optimized] [--skip-mir-pass=NAME,...] [--stdlib PATH] [--no-std] [--target TRIPLE] [--step-limit N]
```

What the program writes to standard output is written there. The exit code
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
- **an integer made from an address** - its allocation, its byte offset
  there and its type, in place of bits (section 4.1);
- **a float** - an `f32` or `f64` value by IEEE 754, each literal, cast and
  `+ - * /` rounded once, to nearest with ties to even, at its own type (an
  `f32` held widened to `f64`, which holds it exactly, and narrowed back to
  compute); comparisons by IEEE order, where no number equals anything; a
  cast to an integer truncates toward zero, and one whose truncated value
  lies outside the integer type, or of no number, is not covered, as is a
  float's `%` and a cast to a float of an integer wider than 64 bits; a
  byte copy between a float and an integer of its width reads the bytes
  again as the other, and a float read one byte at a time is not covered;
- **a boolean**;
- **unit**;
- **an aggregate** - a struct's, tuple's or fixed array's members, in
  declaration order, each a value;
- **a variant** - an enum's variant number and its payload's values;
- **an address** - an allocation, a path into it, and the type it points
  at (section 4); references and raw pointers are both addresses, and a
  reference's validity is checked where it is read - except a reference
  to the slice item (`&Slice<T>`), which holds the slice's own two words,
  its first element's address and its length (docs/cryo.md section 2.3):
  it is laid out and read as the slice itself, `&` of a slice gives those
  two words where they lie, and a slice method's receiver is them;
- **a function** - a declaration-index entry, for a named function used as
  a value;
- **a closure that captures nothing** - its body, a function value a call
  runs; a closure that captures is an aggregate, the
  struct the type checker made for it, holding each capture by copy or, for
  a capture by reference, its address;
- **a trait object** - an address and the type of the value there, whose table
  it is.

The width of `usize` and `isize` is the target's, read from the target the
build was given.

## 4. Places and memory

Every value lives in a tracked **place**. A place is a slot in an
**allocation**:

- each local and parameter of a running call is an allocation of its own,
  made when the declaration runs and ended when its scope ends;
- each module-level variable is an allocation made, and initialised in
  declaration order, before `main` runs;
- each string literal's bytes are a read-only allocation, ending in a zero
  byte;
- each block a program obtains from the allocator machine rule (section 6)
  is a heap allocation of the size it asked for, ended by `free`; for more
  bytes than a 64-bit host can address, `malloc` answers null.

An allocation holds a tree of cells shaped like its type: a scalar cell, or
one cell per member. Each cell is **uninitialised**, **holds a value**, or
**moved-from**. An address names an allocation, the path of member indices
to a cell, and for an address into an array or a heap block an element
index that pointer arithmetic moves. A heap block is typed by its first
store: a block written as `T*` holds elements of `T`, as many as its byte
size holds at the size the interpreter computes for `T` from the layout
rules (compiler/docs/abi.md); a later access as another type is refused rather than
reinterpreted, except for reading any element as bytes when the element
type is `u8`.

How many bytes a value takes, and where each member of a struct or tuple
lies in it, are type lowering's answers, the ones code is generated from.

Every read and write checks, and reports a violation (section 7) on:

- an access to an ended allocation (a dangling reference or pointer, a
  use after `free`);
- an element index outside the allocation;
- a read of an uninitialised cell;
- a read of a moved-from cell;
- a write through a reference or pointer that is not `mut`;
- `free` of an address that is not the start of a live heap block, or of
  one already freed.

At exit every heap block must have been freed. A block still live is a
**leak** and a violation: this is how the interpreter judges the standard
library's reference counting without trusting it (section 6).

### 4.1 An address as an integer

A compiled program's addresses are wherever its allocator and stack put
them: they differ between `-O0` and `-O2`, between hosts and between runs.
So a program whose output depends on an address's numeric value is not one
two configurations can agree on, and the interpreter must not invent an
answer for it. What a program can rely on is what holds of every placement:
two addresses in one allocation are a fixed distance apart, an address is
as aligned as its allocation's type guarantees and no more, two live
allocations do not overlap (though one may begin where another ends), and
null is zero.

**The numbering.** Each allocation stands at a made-up base: the bases are
handed out in creation order from `0x10000` upward, each aligned to 4096
bytes and placed past the end of the one before with a gap of at least 4096
bytes, and never reused, even after an allocation ends. The integer of an
address is its allocation's base plus its byte offset: the offsets of the
members on its path and its element index times the element's size, by the
layout rules (compiler/docs/abi.md). Null is 0. The numbering is a function of the
program's own evaluation order and of nothing on the host, so it is the
same on every run and on both hosts.

**Provenance.** An integer made from an address keeps the allocation it
came from (the scalar `AddressInteger`, holding the allocation and the byte
offset), and arithmetic keeps it while the result still names a place in
that allocation, its end included. An operation whose result would depend
on the made-up base is refused as not covered (exit 71, the operation
named), so no base ever reaches the output; what remains depends only on
offsets, and so agrees with any compiled build of the same program. Since
no operation the interpreter runs reads a base, it never computes one: the
numbering is what makes the rules below true, not a value it keeps.

To find an address's byte offset every allocation records its element -
the type of a local, a parameter, a temporary or a module-level variable,
one byte for a string's bytes, and for a heap block the type of its first
typed access - and the offset of a cell within an element is the one the
element's layout gives it.  Two pointers are ordered by it when they point
into one allocation, and not covered when they do not.

| construct | result |
|---|---|
| `p as u64` (or any integer type at least as wide as an address) | the base plus the offset, keeping the allocation; an address inside an enum's payload, an optional or a union, whose cell's offset depends on the value held, is not covered |
| `null as u64` | 0, with no provenance |
| `+`, `-` of an integer with no provenance, `++`, `--`, `+=`, `-=` | the offset moved, provenance kept, while it stays within the allocation or at its end |
| `q - p`, both from one live allocation | their distance, with no provenance |
| `x % m` or `x & (m - 1)`, `m` a power of two up to the alignment of the allocation's element type | the low bits, which that alignment leaves to the offset, with no provenance |
| `==`, `!=` between two | equal when the allocation and offset are; two allocations' never are, unless either is at its allocation's end, which is not covered |
| `<`, `<=`, `>`, `>=` between two from one allocation | by offset |
| `==`, `!=` against 0 | false, true: a base is never 0 |
| a widening `as`, or a conversion to a wider integer type | the same integer, provenance kept |
| `x as T*` of an integer with provenance | the address of the cell that starts at its offset, again checked as section 4 says; an offset at which no cell of the allocation starts is not covered |
| `0 as T*` | null |

Not covered, each naming what was met:

- any other operation with an operand that has provenance: `*`, `/`,
  shifts, `^`, `|`, a prefix operator, a mask or modulus that is not a
  power of two up to the allocation's alignment, a narrowing `as`,
  comparing against an integer other than 0, and so anything that hashes,
  prints or folds the value into `mix`;
- an integer moved outside its allocation, past its end or before its
  start;
- ordering, or a distance, between two allocations;
- any operation on an integer whose allocation has ended (a compiled
  program may hand that address to a new allocation, the interpreter never
  does);
- `x as T*` of an integer with no provenance other than 0, since no
  allocation is there;
- reading an integer with provenance where its bits are taken whole: as an
  index, a count, an exit code, a byte, a `printf` argument, or against an
  integer pattern, each of which would take the base apart.

A raw pointer's own `==`, `!=` and pointer arithmetic are unchanged:
the operators over addresses already decide them without integers.

**Why provenance, and not the numbering alone.** With the numbering alone,
every construct above would run and print a number, and a program folding
an address into its hash would print one line interpreted and another
compiled; a disagreement the compiler is not at fault for, reported as one.
Provenance turns that into "not covered" at the operation that let the base
through, and it makes a round trip exact: an integer cast back to an
address finds its allocation by provenance, not by searching the numbering,
so the checks of section 4 still hold of the address that comes back.

## 5. Execution

A call makes a frame: storage for each local of the body, the parameters
given their arguments. A local whose storage the body starts and ends
(`StorageLive`, `StorageDead`) has it between the two, and a use outside them
is a violation; any other has it throughout. The blocks run from the first,
each instruction reading its operands before it writes its result, until one
returns or a panic leaves the frame, whose storage then ends. Calls nested
more than 4096 deep are a violation, so a recursion that does not end stops
the run before it uses up the interpreter's own stack.

Before `main` the library is told of the program's arguments - one, the
program's own name - and of an empty environment, and the program's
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
  definitions `stdlib/core/intrinsics.cryo` gives them; the atomics act on the cell as a plain read and write (a run has
  one thread); `panic` ends the run as a program panic (section 7);
  `location` builds the `Location` of the call: its file, line and column
  and the function it is in, or those of the call that entered the
  outermost `![caller_location]` function around it;
- **foreign functions** and the runtime's, the declarations of an `extern` block, identified
  by the C symbol they bind - a fact of the boundary, not a spelling in
  Cryo: `memcpy`, `memmove`, `memset`, `memcmp` and `strlen` act on cells;
  `printf`, `putchar` and `fflush` write to standard output (the subset of
  `printf` conversions the standard library's print path uses: `%.*s`,
  `%c`, `%s`, `%d`, `%u`, `%llu`); the host's console queries answer that
  standard output is not a console, so a run's output is the same on every
  host; the operating system's random sources (`SystemFunction036`,
  `getrandom`) fill their buffer from a fixed stream, the same in every
  run, so a hash map's per-map key is drawn as the library draws it but
  never varies; `memset` sets one-byte elements to its byte and wider ones
  only to zero (each the integer 0 or the null address).

A machine rule is small and written against the C or LLVM definition of the
operation, never against the compiler's lowering of it. A foreign function
with no rule is not covered (section 7).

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
| 72 | `interpret: step limit reached` | the program ran more steps than `--step-limit` (default 200 000 000) |

A violation is a finding about the program or the compiler, not a refusal: CryoSmith promises programs that never commit one.

## 8. Coverage

Every construct the language has runs, `async` functions, trait objects,
closures and unwinding included, and the standard library runs through its
own bodies. What stops a run as not covered is what lies past the machine:

- a foreign function with no rule of section 6: files, sockets, processes,
  clocks and threads among them. `async main` is one of these, since the
  executor that runs it asks the system for its number of processors to
  start its threads; an `async` function polled by the program's own code
  runs;
- inline assembly;
- an integer made from an address where its numeric value would show
  (section 4.1);
- a trait object read as the two words it is made of, and a run of bytes
  that begins or ends inside a value.

The corpus check reports such a program as not covered, never as agreeing.
Every program CryoSmith writes at its default options and at `--swarm` runs.

## 9. The corpus check's comparisons

`cryogate corpus-check --interpret` adds the interpreter to the comparison
as two configurations on the runner it shares with `smith-diff` (CryoGate's
`smith/run/programs.cryo`): each seed is built at `-O0` and `-O2` as before
and also run with `cryo interpret --mir-phase=built` and with `cryo interpret
--mir-phase=optimized`, the two ends of what the compiler does to MIR. The
builds are judged first, exactly as without `--interpret`; a seed whose
builds pass then passes when each interpretation prints the same line and
exits 0, and the releases agree (below). `smith-diff --interpret` puts the
same two among its others, and its verdict leaves a not-covered configuration
out of the comparison.

**The releases.** A hash says nothing of where a value is released, so the
`-O0` build and both interpretations run with `--trace-releases`, which
writes a line to standard error as the program enters each function of its
own, `[trace] enter <function> <file>:<line>`, and one for each destructor
run by a release those functions make, of a value or of a part of one,
`[trace] release <type>`. The three must write the same lines in the same
order, and where they part the seed fails, named by the first line that
differs. An interpretation never varies; a build that walks a hash map
releases in an order of its own each time, so where it writes the same
lines as the interpretations in another order it is run up to twenty times
more, and its order is judged only if every run keeps it. The option is an
instrument for work on the compiler, left out of the command line's help.

**The pinned releases.** Three runs that agree may all follow one release
that MIR was built with in the wrong place. A pinned corpus therefore holds,
beside each seed's hash, what its release trace comes to: the number of its
lines and a digest of them. A seed whose trace comes to anything else fails.
The digest says that a release moved and not which: run the compiler that
pinned the corpus and the one under test on the program with `cryo interpret
--trace-releases`, and compare the two traces. A change that is meant to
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

# The reference interpreter

`cryo interpret <file>` runs a Cryo program without generating code. It is
the oracle of CryoSmith's corpus check (DESIGN.md section 9, item 12): a
second executor of the language that shares the compiler's front end and
nothing after it, so a program it runs and a compiled build print the same
`cryosmith-hash` line, or one of them is wrong.

Comparing `-O0` with `-O2` cannot see a mistake both levels make. The
interpreter is written against the language reference, not against code
generation, so it sees three classes the agreement check is blind to:

- **a miscompile shared by every optimisation level** - wrong IR before the
  optimiser runs, such as a `match` binding that aliases its subject where
  the language copies it;
- **a standard library defect both builds link** - the library is the same
  archive at every level, so a miscounting `Rc` passes the agreement check;
- **aliasing and ownership errors** - a read after a move, a double drop, a
  drop that never runs - which a compiled program may survive silently.

It also checks CryoSmith's own guarantees: a generated program that reads
an uninitialised value, indexes out of range, divides by zero or shifts by
the width is refused by the interpreter even where a compiled build happens
to print a hash.

It is slow - a tree walk over the typed program, two orders of magnitude
behind a compiled build - which suits the small programs CryoSmith writes.

## 1. Where it lives

The interpreter is a module of the compiler, `compiler/src/compiler/interpret/`
(namespace `compiler::interpret`), reached by the command `cryo interpret`.
It is part of the compiler because the program it needs - parsed, resolved,
type-checked and monomorphised - exists only inside the compiler, and a
second front end would be a second set of name and type rules to drift.

The command builds the program as `cryo check` does, through the same
multi-module project driver, with the standard library loaded and
type-checked from source, in a compile mode of its own,
`CompileMode::Interpret`:

```
parse -> resolve names -> declare -> resolve types -> type-check bodies
      -> monomorphise -> resolve generic expressions -> validate generics
      -> check moves -> lower bodies to THIR and MIR -> lay types out
      -> [interpret main]
```

The mode leaves drop insertion **out**. Drop insertion
rewrites the program for code generation (it writes drop calls and drop
flags into the tree), and the interpreter keeps its own account of moves and
drops (section 5); reading a tree that pass had rewritten would make the
interpreter agree with the pass by construction. The move check reports
rather than rewrites, and it runs here as in every build: a program it
refuses is refused with the build's diagnostic and never run. A read after
a move that the check let through is still the interpreter's own finding.

### 1.1 The second interpreter

`cryo interpret --mir-phase=elaborated <file>` runs the program from its MIR, the
graph of basic blocks the compiler builds of every body, in place of the
typed tree. Both interpreters run on one **machine**
(`interpret/machine.cryo`): the memory of section 4, the operators, the casts
and the functions of section 6. They differ only in how they walk a body,
`interpret/interpreter.cryo` by the rules of section 5 and
`interpret/mir_interpreter.cryo` by doing what each MIR instruction says, so
where they disagree, the MIR was built wrong or the language was read wrong.

The phase named is the one that runs: `built` as the body is first made,
`elaborated` with every release decided, `optimized` after the passes a build
that generates code runs over it. `--skip-mir-pass=<name>,...` leaves passes
out, here and in a build: where a program runs wrongly only at `optimized`,
the pass whose absence mends it is the one at fault.

What MIR writes out it also decides: a division by zero, a shift by the
width and an index out of range are its checks, which panic as a compiled
program's do (exit 101), where the reference interpreter reports a
violation. A panic unwinds through MIR's cleanup blocks, so `catch_unwind`
runs, where the reference interpreter stops at the panic and releases
nothing more. A program built without the standard library allocates with
its own `__cryo_alloc` and `__cryo_dealloc` where it defines them. `Rc`'s
handles are not counted again (section 6).

### 1.2 The interpreter of THIR

`cryo interpret --front-end=hir <file>` checks the program on HIR and runs
the THIR of its bodies (`interpret/thir_interpreter.cryo`, with
`thir_frame.cryo`, `thir_values.cryo` and `thir_matches.cryo`), on the same
machine. It is the reference interpreter of the HIR front end: it reads no
MIR and shares nothing with the MIR builder, and it keeps its own account of
moves and releases by the rules of section 5. Where the program has a body
whose THIR the HIR front end cannot build yet, the command refuses it with
E0900, as a build does.

A generic body is not copied. It runs at the types a use of it gives: each
set of them is an instance of its own, the type of every expression in it
settled through what its parameters stand for, and the function a call in
it runs found from those types (`thir/instances.cryo`), by the
implementation the types select. A function with type parameters of its own
is named in the release trace as a compiled program names its copy: with
what they stand for. A closure given where a function is declared runs as
its own copy of the function, named by the closure too.

What it does not run yet: an `async` function (reported as not covered, as
the tree interpreter reports `await`). A program whose move the move check
refuses is not refused before it runs: that check runs on MIR, which this
front end does not build yet, so the interpreter reports the read of the
moved value itself (exit 70).

The command line:

```
cryo interpret <file> [--front-end=hir] [--mir-phase=built|elaborated|optimized] [--skip-mir-pass=NAME,...] [--stdlib PATH] [--no-std] [--target TRIPLE] [--step-limit N]
```

What the program writes to standard output is written there. The exit code
is the program's own (what `main` returns) when it runs to its end; a
refusal by the front end exits 1, as `cryo check` does; anything the
interpreter itself reports exits with a code of its own (section 7).

## 2. What it reads from the compiler

Everything the interpreter knows about a name comes from the resolver and
the type checker, through the doors they already expose
(compiler/docs/resolution-rules.md). It never looks a spelling up, never adds a
finder, and never branches on a name.

| question | answered by |
|---|---|
| which binding a name reads | the identifier's `ResSlot` (a `Res::Local` symbol, a definition) |
| which function a call runs | the call's `CalleePin`, read through the declaration index (`CalleePin::entry`, `DeclarationIndex::entry_decl`) |
| which field a member access reads | the access's `MemberPin` |
| which implementation a trait object calls | the conversion's `ObjectConversionExpr.implementation` and the call's `resolved_trait_slot` |
| which language item a lowering calls | the slot's `ResSlot::Lang` item, through the declaration that claims it |
| whether a call runs a language item's method | the receiver's entry for the claimed definition (`DeclarationIndex::method_entry_on`), compared with the call's pinned function |
| what type a value has | the expression's `resolved_type` in the type arena |
| how a generic body runs at a type | the monomorphiser's copy, which the pin names: generics are interpreted as the compiler instantiated them |
| whether a callee is an intrinsic | `CalleePin::intrinsic_kind`, the kind registration put on the entry |

If something the interpreter needs is not recorded by the front end, it is
not reconstructed from text: the construct is reported as not covered
(section 7), and the missing record is raised as a question for the front
end's owners.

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
- **a closure that captures nothing** - its lambda node, a function value
  whose body a call runs; a closure that captures is an aggregate, the
  struct the type checker made for it, holding each capture by copy or, for
  a capture by reference, its address;
- **a trait object** - an address and the implementation its table is.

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
section 5.1's rules over addresses already decide them without integers.

**Why provenance, and not the numbering alone.** With the numbering alone,
every construct above would run and print a number, and a program folding
an address into its hash would print one line interpreted and another
compiled; a disagreement the compiler is not at fault for, reported as one.
Provenance turns that into "not covered" at the operation that let the base
through, and it makes a round trip exact: an integer cast back to an
address finds its allocation by provenance, not by searching the numbering,
so the checks of section 4 still hold of the address that comes back.

## 5. Execution

The interpreter walks the typed tree of each function body. A call pushes a
frame holding the frame's allocations, binds each parameter to a fresh
allocation, runs the body, and pops the frame - ending its allocations in
reverse order of creation, dropping first what section 5.3 says to drop.
Calls nested more than 4096 deep are a violation, so a recursion that does
not end stops the run before it uses up the interpreter's own stack.

Before `main` the library is told of the program's arguments - one, the
program's own name - and of an empty environment, and the program's
module-level variables whose values are computed are computed: a module's
after those of the modules it depends on, each module's as declared. One of
the standard library's is computed when it is first reached.

### 5.1 Expressions

Operands are evaluated **left to right**, each completely before the next
(docs/cryo.md section 5.8): a binary operator's left operand first, `&&`
and `||` the right one only when the left does not decide; an assignment's
place before its value; a call's arguments in written order, the receiver
first.

| construct | rule |
|---|---|
| literal | the value its text spells, at the literal's resolved type, reduced as two's complement reads it: the only literal past its type's range the type checker admits is the magnitude of a least value, `-9223372036854775808`, which is negated at once |
| name | a read of the binding's place: a copy for a `Copy` type, a move otherwise (section 5.3) |
| implicit conversion | the type checker records none as a node: a value stored where another integer type is expected (an initializer, an assignment, an argument, a return, a field, an arm) is converted keeping its value, and a conversion that would change the value is a violation; where a float type is expected, an integer or a narrower float is converted to it |
| `+ - *` | each operand converted to the expression's type keeping its value (docs/cryo.md section 2.9: two operands compute in the type that holds both), computed exactly, then reduced to that type's width (wrapping, docs/cryo.md section 5.1) |
| `=` and the compound assignments | the place found once, then the value, then the store. As a value, what the place then holds, at the place's type; one whose type is not `Copy` has none |
| `/ %` | truncating toward zero; a zero divisor, and `MIN / -1` / `MIN % -1`, are violations |
| `& \| ^ ~` | on the bits at the result type's width |
| `<< >>` | arithmetic right shift on a signed type, logical on an unsigned one; a shift amount not below the width is a violation |
| unary `-` | wrapping negation |
| `== != < <= > >=` | integers compare by their true values whatever their types (docs/cryo.md section 2.9); `string`s by their bytes; booleans, addresses and enums as the type checker allows |
| implicit widening | the value kept, at the wider type: an unsigned value widens as unsigned and a signed one as signed |
| `as` between integers | reduced to the target width (sign-extended from a signed source, zero-extended from an unsigned one, truncated when narrowing) |
| `if` expression, ternary | the condition, then the chosen arm only |
| `match` | the subject once; arms tried in order; the first whose pattern matches runs (section 5.2) |
| call | the callee by its pin; a method's receiver first.  In a `&this` or `mut &this` method `this` names the receiver's value where it lies - the type checker types `this` as the owner type, not a reference - reached from the object through as many references and pointers as it takes; a `this` method gets the value moved in. A method called through its type's path takes its receiver as its first argument, by the same rule. What a call passes past a variadic function's own parameters is kept as a list its last parameter, `args...`, is the address of |
| field | the member at the pin's index of the place or value |
| struct literal | each field's value in the order written, then defaults for the fields not written, stored in declaration order |
| array literal of `[T]` | the elements in the order written (a repeat's value once, then its count) in a heap block the function claiming the `alloc` language item gives, its body interpreted; the array holds the block's address, its length and its capacity, both the number of elements - the growable array's first three members, checked to be an address and two integers; no elements, no block |
| `&x`, `mut &x` | the address of `x`'s place |
| `*p` | the cell `p` addresses, checked as section 4 says |
| closure | one that captures: the value of its struct, each field initialized in capture order from the capture's value where the closure is made (the type checker's `capture_values`: the binding, or `&binding` for a capture by reference); a call is the struct's `__call__` method, by the call's pin. One that captures nothing: a function value naming the lambda; a call binds its parameters and runs its body |
| trait object call | the method in the object's implementation at the call's slot |
| `?` | the type checker's desugaring (`Try::branch` and `FromResidual::from_residual`), interpreted |

### 5.2 Patterns

A pattern is tested against the subject's value without moving it, and
every alternative of an arm is tested before any binding is made. A
binding is made on entering the arm, by docs/cryo.md section 7.2: in a
subject matched by value, a binding not written `mut` whose type is `Copy`
is a **copy** of the payload - so assigning the subject in the arm does not
change the binding; every other binding (a `mut` one, one of a type that is
not `Copy`, and every binding of a subject reached through a borrow or a
pointer) names the payload where it lies, owning nothing, so moving out of
it moves out of the subject. A nested pattern tests the payload's own
value; `_` matches anything and binds nothing. An arm that moved part of
a subject matched by value out has taken it apart: when the arm ends, the
rest of the subject is released, as the subject's own release would
release it, where the compiled program releases what the arm did not give
away.

### 5.3 Moves and drops

The interpreter keeps its own account, by the rules of docs/cryo.md
section 15, and reads nothing the compiler's ownership passes decided:

- a read of a place whose type is not `Copy` moves it: the cell becomes
  moved-from, and a later read of it is a violation;
- assigning a place releases the value it held, if any, and that value is
  the oldest in play, so it is released last: the right side's value is
  completed, the statement's temporaries are released, the value is
  stored, and then the displaced one is dropped; what the place holds is
  read only after the right side has run, so a right side that moves the
  place itself out (`v = if (c) { v } else { .. }`) leaves nothing to drop;
  a place with nothing to release, whose type has no destructor, is
  stored as soon as the right side's value is complete, before the
  statement's temporaries are released;
- a statement's temporaries are released when it ends, the newest first,
  and a result the statement discards is the newest of them, so it is
  released before any temporary it borrows (docs/cryo.md section 15); a
  temporary is made when its value is complete, so a struct, tuple, array,
  variant or closure built while its members made temporaries of their own
  is newer than all of them; a declaration the language marks as keeping them (a `for` loop's iterable)
  keeps them until its block ends, after the block's bindings are dropped;
  one whose type owns nothing has nothing to release, and its storage lasts
  until the block ends (docs/cryo.md section 15);
- a declaration that takes a value apart moves each named part out and
  drops no part twice: the value itself is moved from with its parts;
- what an async function holds is released once the value its `return`
  gives is made and the function's own locals are dropped;
- at the end of a scope, every live binding the scope declared that is not
  moved-from and whose type has a destructor is dropped, in reverse order
  of declaration; a struct's members are dropped after its own `drop`, in
  declaration order, and a moved-from member is skipped;
- `mem::drop(v)` and a discarded value drop at once.

A type has a destructor when it implements the `Drop` language item, or
holds a member that does. Dropping runs the implementation's `drop` body,
interpreted like any other.

## 6. The machine

Every function with a body is interpreted, the standard library's included:
`wrapping_add` runs its body (`this + other` at its type), `fmt::println`
runs its body down to the C library call that writes the bytes, and `Rc`
counts with its own code, held to the interpreter's own count of its
handles (below). A function with no body is the **machine**, and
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
alone does not check is a library function whose every result is wrong in
the same way at every call, such as a `strong_count` that answers one more
than the count: the hash agrees with the compiled program's because both
ran the same code.

**`Rc`'s count, checked against the interpreter's own.** So `Rc`'s three
count-keeping functions claim language items - `rc_clone` (its `clone`),
`rc_strong_count` (its `strong_count`) and `rc_release` (its `Drop`
implementation's `drop`) - and the interpreter, still running their
bodies, holds them to a count it keeps itself
(`compiler/src/compiler/interpret/shared_handles.cryo`). A handle is a
value of the type the `rc` item claims, and the block it points at is the
heap allocation its one member addresses. A struct literal of that type
makes a handle, the only construct that makes one; `rc_release` on a live
handle ends one; a move keeps the same handle, and a copy by bytes makes
none. Which function a call runs is read off its pin and compared with the
receiver's entry for the claimed definition (`method_entry_on`), never off
a name. The rules:

- `rc_clone` makes exactly one handle, to its receiver's block;
- `rc_strong_count` answers the number of live handles pointing at its
  receiver's block;
- `rc_release` of the last handle drops the shared value (the block's
  value of the type `Rc`'s first argument names, when that type has a
  destructor) before it returns; a release of any other handle drops
  nothing there and leaves the block allocated;
- a release of a handle whose block no live handle points at, and a call
  on a handle already released, is a violation.

Each broken rule is a violation (section 7). The leak check still judges
whether the block is freed once nothing points at it.

## 7. What it reports

The interpreter writes one line to standard error for anything it reports,
and exits with its code:

| exit | line | meaning |
|---|---|---|
| main's value | (none) | ran to the end |
| 1 | the front end's diagnostics | the front end refused the program |
| 101 | `interpret: panic: <message> at <file>:<line>:<column>` | the program panicked, as a compiled build would |
| 70 | `interpret: violation: <what> at <file>:<line>:<column>` | the program broke a rule of section 4 or 5: undefined or spec-forbidden behaviour, or an interpreter defect |
| 71 | `interpret: not covered: <construct> at <file>:<line>:<column>` | the program uses a construct the interpreter does not run yet |
| 72 | `interpret: step limit reached` | the program ran more steps than `--step-limit` (default 200 000 000) |

A violation is a finding about the program or the compiler's front end, not
a refusal: CryoSmith promises programs that never commit one.

## 8. Coverage, by generator stage

Each unit lands with its forms, its tests and a corpus agreement run over
seeds generated with only the features covered so far.

| unit | stage | forms |
|---|---|---|
| I1 | 1 | integers and booleans, exact wrapping, guarded operators, shifts, division, casts, widening, `if` expressions and statements, the three loop shapes, `break`/`continue`, calls, early returns, module-level `observed`, `mix`, and everything `fmt::println` and the f-string's lowering run: structs, `match` on the library's enums, arrays, raw pointers, the allocator, trait objects (`Formatter`'s sink) |
| I2 | 2, 3 | structs, defaults, literals, field reads and writes, methods (static, `&this`, `mut &this`), constants; generic functions, structs and methods as the monomorphiser copied them; overloads by their pins |
| I3 | 4 | enums, payloads, generic enums, `match` statements and expressions, nested patterns, the copy rule for bindings |
| I4 | 5 | closures, captures by copy, function values, generic closures, callable bounds |
| I5 | 6 | traits, bounded calls, trait objects, default methods, supertraits, enum implementations |
| I6 | 7 | owned values, moves, references, `mem::drop`, discarded results, `Box`, `Rc`, `Option`, `Result`, `?` |
| I7 | 8 | strings, arrays, collections |
| - | 9 | checksums and identity checks: an enum's own methods matching `this`, `&` of a local given to a static method, a closure capturing a struct or an enum, a generic function at an owned struct; they ran with no change to the interpreter |

Generics are interpreted as the monomorphiser instantiated them: each call
runs the copy its pin names. The interpreter checks the language's rules on
the instance it runs, which is what the compiled program runs too.

**Status.** I1 to I5 are done, and I6 to I8 run: closures as section 5.1
says; a call through a trait object, a supertrait's method included, by
the implementations the type checker recorded with the object's table
(the conversion's implementation, or its copy for the value's type); moves,
drops and the release rules of section 5.3; `Box`, `Rc`, `Option`, `Result`
and `?`, strings and slices through the standard library's own bodies.
Every construct the default features generate runs: a 200-seed default
corpus reports nothing not covered.  Anything the interpreter meets that it
does not run stops the run as not covered; the corpus check reports such a
program as not covered, never as agreeing.


## 9. The corpus check's comparisons

`cryogate corpus-check --interpret` adds both interpreters to the
comparison as configurations on the runner it shares with `smith-diff`
(CryoGate's `smith/run/programs.cryo`): each seed is built at `-O0` and
`-O2` as before and also run with `cryo interpret` and with `cryo interpret
--mir-phase=optimized`. The builds are judged first, exactly as without
`--interpret`; a seed whose builds pass then passes when each interpreter
prints the same line and exits 0, and the releases agree (below).
`smith-diff --interpret` puts the reference interpreter among its others,
and its verdict leaves a not-covered configuration out of the comparison.

**The releases.** A hash says nothing of where a value is released, so the
`-O0` build and both interpretations run with `--trace-releases`, which
writes a line to standard error as the program enters each function of its
own, `[trace] enter <function> <file>:<line>`, and one for each destructor
run by a release those functions make, of a value or of a part of one,
`[trace] release <type>`. The three must write the same lines in the same
order, and where they part the seed fails, named by the first line that
differs. The interpreters' runs never vary; a build that walks a hash map
releases in an order of its own each time, so where it writes the same
lines as the interpreters in another order it is run up to twenty times
more, and its order is judged only if every run keeps it. The option is the MIR
work's instrument, left out of the command line's help, and goes when
compiled code is made from MIR.

The interpreters' verdict for a seed is one of: **agrees**, **disagrees**
(a different hash or other releases, which fails the seed and names which
side differs), a
**violation**, a **panic** or a **step limit** (each fails the seed), or
**not covered** - which does not fail the seed but is never counted as
agreement: the summary line counts the seeds the interpreter ran and the
seeds it did not cover, each by its construct, so a corpus the interpreter
skipped entirely reads as `0 interpreted`, never as a pass. A seed either
interpreter does not cover counts as not covered. A pinned corpus
(`--expect`, verify's `smith` gate, and `--pin`, which writes one) is the
exception: there a seed the interpreter does not cover fails, so the pinned
seeds are interpreted whole.

Without `--interpret` the check's report is the same bytes as before the
interpreter existed.

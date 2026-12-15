# Roadmap

The work planned for after 1.0. Nothing here is a promise of a date; the
order within a section is roughly the order the work is expected to land.
What 1.0 keeps stable while this lands is in
[section 25 of the reference](https://cryolang.org/docs/language/stability).

## Known limitations in 1.0

Four defects are known and left open for 1.0. Each has a workaround, and
each is a program that is refused or a program that compiles when it should
not, never a miscompile of a program 1.0 accepts.

**A string view can outlive the text it points into.** A `Str` taken from an
element of a temporary `Array<String>` and assigned to a variable that lives
longer than the array compiles without a word, and reading it afterwards
reads freed memory. Keeping a view only where it cannot outlive its owner is
phase 3 of the memory-safety rollout below, which 1.0 does not enforce.
Until it is, bind the collection to a local that lives as long as the view,
or copy the text into a `String` you own:

```cryo
import std::collections::str::{ Str };
import std::collections::string::{ String };

function words(text: Str) -> Array<String> {
    mut result: Array<String> = Array::<String>::new();
    result.push(String::from_str(text));
    return result;
}

function main() -> int {
    const all: Array<String> = words(Str::new("kept"));   // lives as long as `kept` does
    mut kept: Str = Str::new("");
    for (word in all.iterate_references()) {
        kept = word.as_str();
    }
    return if (kept.length() == 4) { 0 } else { 1 };
}
```

**`T::from` on a type parameter needs a bound.** A path call on a type
parameter finds methods only through the body's bounds, so `T::from(value)`
in a body whose `T` has no bound is refused with `E0358`, even though
`implement<T> trait From<T> for T` holds for every type. Write the bound:

```cryo
import std::core::convert::{ From };

function through_from<T>(value: T) -> T where T: From<T> {
    return T::from(value);
}

function main() -> int {
    return if (through_from(7) == 7) { 0 } else { 1 };
}
```

**A `for` loop in a generic body cannot loop over a parameter bounded only by
`Iterable`.** Such a body is refused where it is written (`E0306`), whether
or not anything calls it. Bound the parameter by `Iterator` and pass it the
collection's `iterate()`, or loop where the collection's type is known:

```cryo
import std::core::iter::{ Iterator };

function count_all<I>(items: I) -> i64 where I: Iterator<i32> {
    mut n: i64 = 0;
    for (item in items) { n = n + 1; }
    return n;
}

function main() -> int {
    mut numbers: Array<i32> = Array::new();
    numbers.push(1);
    numbers.push(2);
    return if (count_all(numbers.iterate()) == 2) { 0 } else { 1 };
}
```

**A Windows program links standard-library code it does not use.** The empty
program is about 1.7 MB on Windows, because an always-linked object holds a
generic instance whose methods reach the hash map's keyed hasher and, through
it, the secure random source. Nothing runs that the program does not call; it
costs size only.

## Memory safety

Version 1.0 enforces phase 1 of the
[memory-safety rollout](https://cryolang.org/docs/language/ownership-copy-and-drop#155-memory-safety):
every local is initialised before it is read, no reference is carried out of
its function, generic bodies are checked once against their own parameters,
values are released once, and the run-time checks on indexing, division and
shifts. The later phases are designed and not built. Each arrives in a 1.x
release as a warning, so programs can move to it, and becomes an error at
2.0:

| phase | rules | 1.x warning | 2.0 error |
|---|---|---|---|
| 2 | the operations that need `unsafe` - a raw pointer read or written, a call to a foreign function - refused outside an `unsafe` block; `unsafe function` and `unsafe implement` arrive with it | `W0019` | `E0462` |
| 3 | views: a reference kept only where it cannot outlive its owner, and the collections handing out `&T` instead of `T*` | `W0020` | `E0461` |
| 4 | loans: a place not moved, released or assigned while a reference to it is used, and shared-or-writable at every loan | `W0021`, `W0022` | `E0450`, `E0451` |

Phases 5 (thread safety, with a marker type for values that may cross
threads) and 6 (change counters on collections, so an iterator over a
collection that changed under it is caught) come later still.

A forced unwind will also release what the frame that catches it owns.

## Language

- **Coverage for every `match`.** A `match` over an enum is checked for
  missing variants; a `match` over a tuple, an integer or a string is not,
  and a value no arm takes panics at run time. Such a `match` will be
  refused without a catch-all arm.
- Trait objects that own their value, and conversion of a trait object to
  one of its supertraits. Today a trait object is used through a reference.
- Closures that capture variables, stored in a variable, field or array
  element of function type, or returned as one.
- A checked conversion from an integer to an enum, returning `Option`.
- Constants declared in traits and their implementations, and constants on
  generic types.
- Paths through generic type aliases (`Stack::<i32>::new()`).
- Compound-assignment traits, so `s += x` on a `String` appends in place.
- Loops over `&[T]` and iterators that yield `&T`; a `for` loop in a generic
  body over a parameter bounded by `Iterable`.
- Methods on string literals, `==` between a `string` and a `Str`, and tuples
  with `Eq`, `Clone`, `Debug` and `Display`.
- Primitive type names stop being keywords.
- `![deprecated]` and `![allow]`, so a stable library can evolve.
- Designed, not yet scheduled: compile-time execution, and a scope that sets
  the allocator for the code inside it.

## Runtime and diagnostics

- **The caller's line from async functions.** `![caller_location]` is
  refused on an `async function` today, because its body runs inside the
  future's `poll`, which no caller's location reaches. The future will
  capture its caller's location when it is made, so the standard library's
  async reads report the caller's line when they panic.
- **A crash report on Linux.** A segfault or a stack overflow on Linux ends
  the process with no report, and output still buffered is lost. A fatal
  signal handler on its own stack will report the crash as Windows does,
  flush, and end the process with the signal.
- **A program's own allocator on Windows (1.0.x).** A Windows program that
  defines `__cryo_alloc` fails to link once anything names
  `__cryo_out_of_memory` (the program itself, or the standard library in
  every hosted build): that pulls in the runtime's allocator, whose
  definitions do not yield to the program's there as they do on Linux. A
  program's own allocator will replace the runtime's on both systems.
- Backtraces with symbols on panic, and fuller debug information.
- Smaller programs: a Windows program still links parts of the runtime it
  never uses.

## Standard library

- **HTTP server concurrency.** `HttpServer` serves one connection at a time
  with a synchronous handler. It will serve each connection as its own task,
  with read and write timeouts and a request-body limit set per server
  (today a fixed 16 MiB).
- `TcpStream::peer_address` and `local_address`.
- A lossy UTF-8 decode that replaces invalid sequences.
- `Command` output collected up to a limit.
- `Arc` implements `Deref`.
- An owned result returned by a method called through a reference is
  accepted in async code (it is refused today with E0455).
- Interior-mutability types, Unicode tables, asynchronous file and pipe I/O
  (with a Windows reactor for pipes).
- Left to packages: regular expressions, compression, further cryptography,
  big integers, memory-mapped files, time zones, globbing and further
  collections.

## Compiler

- A pipeline with typed intermediate stages between the syntax tree and
  LLVM, which compile-time execution needs.
- The compiler library in layers, so a tool that reads syntax does not link
  code generation or LLVM.
- The compiler itself built with LLVM optimisation.
- One literal form in a variant's payload: an integer or float written
  directly as a payload element, `Some(-7)`, is tested apart from the literal
  pattern a tuple element holds, `Some((-1, 'q'))`. Both will be the nested
  literal pattern, so one test and one type check serve every literal.

## Tools

- **Language server memory.** The server analyses each open project together
  with the whole standard library: several hundred megabytes per project,
  and a few gigabytes for a project the size of the compiler. One standard
  library analysis will be shared across projects, and modules that did not
  change will not be analysed again.
- Language server: recovery after a parse error, completion on more
  receivers, renaming modules and trait methods, inlay hints, and clients for
  editors other than VS Code.
- A linter with lints that can be denied or allowed.
- The test runner prints its counts per suite and lists every suite.

## Platforms and packaging

- **Linux builds.** The Linux release links glibc statically, and each
  release also ships the files needed to relink `cryo` against another
  glibc. A musl build, or one linked dynamically against the system glibc,
  is planned.
- **macOS and ARM64.**
- **A package registry.** A dependency can be named by version, and builds
  from the cache at the version its lock records. `cryo fetch` is to download
  packages from the registry, and commands to add, search and publish them are
  to follow.
- Two major versions of one library in one build.

## Testing

- An address-sanitizer run, fuzzing in CI, and tracking of compile time and
  binary size.

# Roadmap

The work planned for after 1.0. Nothing here is a promise of a date; the
order within a section is roughly the order the work is expected to land.
What 1.0 keeps stable while this lands is in section 25 of `docs/cryo.md`.

## Memory safety

1.0 checks ownership, moves and destructors. Borrowing is designed and
documented (section 15.5 of the reference); its enforcement arrives in
phases. Each phase ships in a 1.x release as warnings, and its warnings
become errors at 2.0.

1. **The unsafe boundary.** Operations that need `unsafe` - a raw pointer
   read or written, a call to a foreign function - are refused outside an
   `unsafe` block. `unsafe function` and `unsafe implement` arrive with it.
2. **Views.** A reference is kept only where it cannot outlive what it refers
   to, and the collections hand out `&T` where they hand out `T*` today, so a
   `Str` cannot outlive the array it views.
3. **Loans.** A place cannot be moved, released or assigned while a
   reference to it is in use, and a borrow is either shared or writable,
   never both.
4. **Thread safety**, with a marker type for values that may cross threads.
5. **Change counters** on collections, so an iterator over a collection that
   changed under it is caught.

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
- **A package registry.** Dependencies come from git today, pinned by a lock
  file. A registry will let a dependency be named by version.
- Two major versions of one library in one build.

## Testing

- An address-sanitizer run, fuzzing in CI, and tracking of compile time and
  binary size.

# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
The section of a version is the body of its GitHub release.

## [1.0.0-rc.3] - 2026-12-07

The third release candidate for Cryo 1.0; 1.0.0-rc.2 was tagged, but no
release of it was published. The changes since 1.0.0-rc.1 are below. The
pinned compilers that bootstrap a build from source are no longer
committed: the build downloads the one a checkout names.

### Added

- Each Linux release also publishes
  `cryo-<version>-linux-x86_64-relink.tar.gz`: the static `cryo` and
  `cryolsp` linked with everything but glibc, and the link line that
  finishes them, so they can be linked against another glibc, as its
  licence (LGPL-2.1) provides. `THIRD_PARTY_LICENSES/RELINKING.txt` in the
  tarball points to it.

### Changed

- Building from source takes the pinned compiler (`bin/cryo`,
  `bin/cryo.exe`) from a local cache or downloads it from the repository's
  `pins` release, checked against the sha256 its committed sidecar names,
  when the one in `bin/` is missing or is not that pin; `./install.sh --dev`
  puts it in place the same way before linking it. A clone made with
  `git clone --filter=blob:none` leaves the history's old pins behind.
- `unreachable()` and `todo()` report the file and line that called them
  when they panic, as `assert` does, instead of a line in the standard
  library.
- The signature of `main` is checked under E0365, async or not: it takes no
  parameters and returns `i32` or nothing. A generic `main`, one with other
  parameters, or one returning another type, is refused with a help line
  showing an accepted signature. A synchronous `main` may still take the C
  entry point's `(argc: i32, argv: string*)`. An `async function main` no
  longer takes parameters; read the command line through `std::env`.

### Fixed

- A `for` loop in a generic function over a value that is neither an
  `Iterator` nor `Iterable` - such as `&Array<T>` - is refused with E0306,
  as the same loop outside a generic function is, instead of stopping with
  an internal compiler error.
- A statement written at file level, outside every function, is refused with
  E0101 ("expected a declaration, found a statement") where it is written.
  It used to pass `cryo check` and then fail in code generation.
- The headers of one `extern module` block are read as one C translation
  unit, so two headers that reach the same declaration - `<stdio.h>` and
  `<stdlib.h>` on Windows, or two project headers that include a third -
  bind it once instead of being refused with E0207.
- Under the unwinding strategy, a panic raised inside an `Index`
  implementation (`xs[i]` on an `Array`) or a `Deref` one drops the locals
  of the function the index or `*` is written in, as a panic from any other
  call does.
- The locals declared in a lambda that captures nothing are dropped when it
  returns and when a panic leaves it; a thread body written as such a
  lambda included. They used to be leaked on both paths.
- A `main` that returns nothing exits with 0; its exit code used to be
  whatever the last call left behind. A `main` declared
  `(argc: i32, argv: string*)` now sees the command line and environment
  through `std::env` too; it used to find both empty.
- In a freestanding program (`no_runtime = true`), a global whose
  initializer is not a constant expression is refused with E0648. Nothing
  runs before a freestanding `main`, so the value was never computed and the
  global read as zero.
- `std::sys::exit` on Linux flushes what `println` wrote before it ends the
  process, as it does on Windows. Output still buffered - all of it, when
  standard output is a file or a pipe - used to be lost.

## [1.0.0-rc.1] - 2026-12-07

The first release candidate for Cryo 1.0, and the first published release.
Everything below is new.

### What 1.0 checks

Ownership, moves and destructors are checked at compile time; borrowing is
designed and documented, and its enforcement arrives in 1.x. A value is
released exactly once, when its owner goes out of scope, and using a value
after it has moved is an error. Until borrowing is enforced, a program can
keep a reference past its owner, change a value while a reference to it is
read, and use a raw pointer outside `unsafe`. Section 15.5 of the language
reference (`docs/cryo.md`) lists what is checked and what is left to the
author.

Run-time failures are defined: an index out of range, a division by zero,
`unwrap` of `None`, and integer overflow in a `debug` build panic with the
file, line and column of the call that failed, and the program exits with
status 101.

### Platforms

- x86-64 Linux (glibc) and x86-64 Windows. On Windows, programs are linked
  with a mingw `gcc` or llvm-mingw.
- Not in this release: macOS, ARM64, musl.

### Language

- Structs with methods written in their bodies, unions, enums whose variants
  carry payloads, tuples, fixed-size arrays, type aliases, `T?` for
  `Option<T>`, and integers from `i8`/`u8` to `i128`/`u128`.
- Pattern matching with literal, binding, wildcard, nested enum, tuple and
  or-patterns, inclusive range patterns `a..=b`, and guards. A `match` must
  cover every case. A range pattern written `a..b` is refused (E0113) with a
  fix that writes `a..=b`; in an expression, `a..b` is half-open.
- Traits with default methods, supertraits, associated types and constants,
  `where` bounds, implementations for primitive types, operator overloading,
  derived implementations (`with [Eq, Ord, Hash, Clone, Debug, Default]` and
  the data-format traits), opaque return types (`implement Iterator<T>`),
  and trait objects used through a reference (`virtual &Trait`).
- Generics, monomorphised, and `static match` to choose code by type at
  compile time.
- Closures, written `(x: i32) -> i32 { return x + 1; }`, and `move`
  closures.
- `async` functions, methods and trait methods, `await` in any expression,
  and `async function main`. A reference held across an `await` is refused
  (E0455).
- f-strings: `f"{name}: {count:>5}"`, formatted through `Display`, or
  `Debug` with `{value:?}`.
- `?` to pass an error on, `??` to supply a default for an `Option`, and the
  `|>` and `<|` pipelines.
- `extern "C"` declarations, C header import
  (`extern module c := "C" { #include <stdio.h> }`), `![repr(C)]`,
  callbacks, and inline assembly.
- Items are public unless marked `private` (their module) or `internal`
  (their package).
- Reserved for later use, and refused as names (E0100): `macro`, `auto`,
  `unsigned`, `tuple`, `optional`.
- A string literal is a `string`, the C string, unless another type is asked
  for; calling a text method on one is refused with help that says to write
  a `Str`.

### Standard library

- Written in Cryo; `docs/stdlib-api.txt` lists every declaration.
- Collections generic over their allocator: `Array`, `HashMap`, `HashSet`,
  B-tree map and set, `Deque`, `BinaryHeap`, `String` and the `Str` view;
  `Box`, `Rc`, `Arc`, arenas and pools. Element accessors and iterators hand
  out references (`&T`, `mut &T`); `as_pointer` and `as_mutable_pointer`
  give raw pointers. Assigning to an element (`xs[i] = v`) releases the
  element it replaces.
- Iterators with lazy adapters (`map`, `filter`, `zip`, `enumerate`,
  `flat_map`, `step_by` and more) and `collect` into any collection.
- Text and formatting, files, directories and paths, the environment, child
  processes, time and clocks, random numbers (a seeded generator and the
  operating system's), logging.
- Threads, scoped threads, thread-local values, mutexes, read-write locks,
  condition variables, atomics and channels. `Send` and `Sync` are worked
  out from a type's fields and checked where a value crosses to another
  thread.
- An async executor with an epoll reactor on Linux and an IOCP reactor on
  Windows; timers; `join`, `select` and `timeout`; TCP and UDP sockets and
  DNS.
- HTTP/1.1 server and client, HTTP/2, WebSocket and TLS (OpenSSL), all
  **Preview**: their shape may change in a 1.x release. TLS matches a host
  name against the certificate's subject alternative names only.
- JSON, YAML and TOML over one value model, base64, SHA-1 and SHA-256.
- A test framework: `![test]`, `![ignore]`, `![should_panic]` and
  assertions.
- `ffi`, `sys` and `core::intrinsics` are **Unstable**: they bind the
  platform or the compiler as it is.
- A library function that panics on a bad argument (`unwrap`, `expect`,
  `Array.remove`, ...) reports the caller's line.

### Tools

- One `cryo` command: `init`, `build`, `run`, `test`, `check`, `fmt`,
  `fetch`, `update`, `vendor`, `interpret` (experimental), `demangle`,
  `version`.
- `cryo init [dir]` scaffolds a project without asking anything: `dir`
  defaults to the current directory and is created if missing, the project
  is named after it (or by `--name <name>`), `--library` makes a library,
  and a `.gitignore` is written. It never overwrites a project's files.
  `cryo <command> --help` prints the same help as `cryo help <command>`.
- Builds default to the `debug` profile (no optimisation, debug
  information, overflow checks); `--release` builds optimised. A project
  sets its own default with `[profile] default` in `cryoconfig`.
- Incremental builds reuse an unchanged module's object.
- Dependencies from git, pinned by version, tag, branch or commit, with a
  lock file holding each one's commit and content hash.
- `cryo fmt` lays out indentation, trailing space and blank lines.
- Diagnostics carry error codes, labelled spans, and fixes that
  `--apply-fixes` applies; type names print as the file would write them.
- `cryolsp`, a language server: diagnostics while you type (for a project
  that analyses within three seconds; on save above that), hover,
  definition, references, rename, completion, signature help, symbols,
  semantic highlighting, inlay hints, formatting and quick fixes.
- A VS Code extension, `cryo-analyzer-<version>.vsix`, attached to the
  release.

### Install

- `install.sh` (Linux) and `install.ps1` (Windows) install into `~/.cryo` or
  `%USERPROFILE%\.cryo`, check that programs can be linked, and offer to
  install a C toolchain when they cannot. They replace or remove a directory
  only when it is empty or holds a Cryo install.
- A `.deb` for Debian and Ubuntu, and a per-user `.msi` for Windows.
- The Linux compiler is one static binary; the release ships the licence
  notices of the libraries linked into it.
- The Windows binaries are not code-signed, so SmartScreen warns before the
  MSI or a downloaded `cryo.exe` runs: choose **More info**, then **Run
  anyway**. The README and the install page say so, and say that there is
  no macOS or ARM64 build yet.

### Fixed in this candidate

- A `match` on an enum is checked for every value at every depth, in
  generic enums (`Option`, `Result`, a program's own) as in any other: an
  arm such as `Result::Err(Problem::First)` covers only that inner variant,
  and a match that leaves a value unmatched is refused (E0405), naming each
  missing pattern and suggesting an arm for it. Such a match on a generic
  enum used to compile and panic on the value no arm matched.
- `extern function f(...);` and `extern "C" function f(...);` declare one C
  function on their own, as the grammar and the reference describe; the
  parser used to accept only the `extern "C" { ... }` block.
- `![functions_only]` over a header whose prototypes name its records or
  enums (`<ctype.h>` on Windows, for one) binds those prototypes through
  the types' C layouts; it used to stop with an internal compiler error
  (E0900).
- `cryo interpret --step-limit=N` works as `cryo help interpret` describes;
  it used to be refused as an unknown flag.

### Not in 1.0

- Borrow checking (above), `unsafe function` and `unsafe implement`.
- Owning trait objects; storing or returning a capturing closure as a
  function type.
- Backtraces on panic, and debug information beyond function-level line
  tables. A stack overflow is reported on Windows; on Linux a crash
  (a segmentation fault, a stack overflow) ends the program without a
  report.
- Asynchronous file and pipe I/O.
- A package registry.
- The language server analyses a project together with the whole standard
  library: several hundred megabytes per open project, and a few gigabytes
  for a project the size of the compiler.

### Stability

Section 25 of `docs/cryo.md` states what 1.0 promises: a program 1.0
accepts keeps compiling with the same meaning through every 1.x release,
with the exceptions it lists (among them the borrowing checks, which arrive
as warnings in 1.x and become errors at 2.0); a Stable library declaration
keeps its name, signature and behaviour; the commands, flags, exit codes and
`cryoconfig` keys stay. There is no stable ABI or symbol naming between
compiler versions, except through `extern "C"` and `![repr(C)]`.

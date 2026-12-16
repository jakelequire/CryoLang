# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
The section of a version is the body of its GitHub release.

## [1.1.0] - 2026-12-15

Cryo 1.1 brings the package registry into the `cryo` command, lets a package
bring the C library it binds, and adds the everyday methods arrays were
missing. A program 1.0 accepts builds unchanged, but for three cases named
under Changed: two unsound shapes, and code that names the type 1.0 gave a C
constant.

### Added

- A dependency can be a package of the registry: `cryo-tar = "^0.1"` under
  `[dependencies]`, or `{ version = "^0.1" }`. `cryo fetch` chooses a version
  every requirement accepts, downloads it, and checks it against its SHA-256;
  `cryo update` moves it to the newest accepted. A build takes the version from
  `cryoconfig.lock` and the files from the cache, and never downloads. The
  lock of such a project is schema 4, and the first fetch takes what
  `cryopkg.lock` recorded; any other project's lock stays schema 3.
- `cryo add <name>` and `cryo remove <name>` change `[dependencies]`, leaving
  the rest of the cryoconfig as it was written, and fetch. `cryo pkg search`,
  `info`, `tree` and `outdated` ask about packages. `--registry URL` or
  `CRYO_REGISTRY` names another registry.
- `cryo upgrade` replaces the install with the newest release, once it is
  downloaded and its SHA-256 checked, and `cryo upgrade --check` only says
  whether there is one. An install the `.deb` or the MSI made is upgraded by a
  newer one, and the command says how. Cryo looks for a release at no other
  time.
- A library is published from `cryo`: `cryo pkg login` keeps an API token,
  `publish` packs and uploads the library, and `yank`, `deprecate` and `owner`
  manage it afterwards. `pack`, and `publish --dry-run`, show what would be
  sent. A package that another machine could not build is refused: one that
  holds a compiled library, or that imports a `vendor::` library it does not
  declare.
- A package declares the C libraries it uses in `[native.<name>]` sections:
  the headers to bind, the system's library, and the C source to build when
  the system has none. Its own files import one as `vendor::<name>`, and a
  program that depends on the package needs no `cryo vendor` and no `[link]`
  section for it. `use = "system"` or `"bundled"` in the program's cryoconfig
  chooses the copy, and the lock records which one was used.
- A version requirement takes `>`, `>=`, `<`, `<=`, wildcards (`1.2.*`, `1.x`,
  `*`), ranges (`1.2 - 2.3`), parts that must all hold (`>=1.2, <1.5`) and
  alternatives (`^1 || ^2`), as the package registry does.
- `Array` has `map`, `filter`, `join`, `for_each`, `fold` and `enumerate`:
  `names.join(", ")`, `numbers.map((n: &i32) -> i32 { return *n * 2; })`.
  Each takes its elements by reference, so it works for elements that own
  memory, and `filter` keeps clones and leaves the array as it was. `Slice` has
  `for_each`, `fold` and `enumerate`, and `Deque` has `for_each` and `fold`.
- `Arc<T>` and `Rc<T>` dereference to the value they share: `service.health()`
  on an `Arc<Service>`, where 1.0 needed `service.get_reference().health()`.
- `HttpServer.run_concurrent()` serves each connection in a task of its own, so
  a client that connects and says nothing no longer holds up the others.
  `run_concurrent_on(listener)` does so on a listener the caller bound, such as
  one on port 0. `with_body_limit(bytes)` bounds a request's body; a larger one
  is answered 413.
- `TcpStream.peer_address()` and `local_address()`;
  `String::from_utf8_lossy(bytes)`, which replaces what is not UTF-8 with
  U+FFFD; and `Command.collect_at_most(limit)`, which keeps the first `limit`
  bytes a child writes to each stream and discards the rest.
- A method call that a type's own method answers, while a trait implemented for
  the type offers one of the same name, warns (`W0019`) and names both. The
  type's own method is still the one called.

### Changed

- Two shapes of program that 1.0 compiled into memory errors are reported. A
  `match` used as a value, on a field of a local, whose arm gives the payload
  away released it twice, and is refused (`E0453`); write it as a `match`
  statement. A value given where an enum variant's payload is a reference
  crashed when it was read: the payload now holds the value's address, and the
  missing `&` warns (`W0023`).
- The compiler is a program of its own, `cryoc`, installed beside `cryo`.
  `cryo` answers `init`, `add`, `remove`, `fetch`, `update`, `pkg`, `upgrade`,
  `version` and `help`, and runs `cryoc` for everything else, so every command works as
  it did. A script
  that copies `cryo` alone out of an install must copy `cryoc` with it.
  `cryo version --verbose` reports both programs.
- On Linux the `cryo` command loads the system's OpenSSL 3, and needs glibc
  2.34 or newer; `cryoc` and `cryolsp` are static, as before. The installer
  offers to install OpenSSL where it is missing, and the `.deb` depends on it.
  On Windows the two DLLs of OpenSSL 4.1 are installed beside `cryo.exe`.
- A constant bound from a C header, by `extern module` or `cryo vendor`,
  has the type C gives it. Integer arithmetic in a macro takes its C type:
  `#define SIZE_UNKNOWN (0ULL - 1)` is now a `u64` holding 2^64 - 1, where
  it was an `i32` holding -1, so a comparison with the `u64` a function
  returns could never be true. A hexadecimal or octal literal too wide for
  `int` is unsigned (`0xFD2FB528` is now `u32`, was `i64`), and a literal
  with an `ll` suffix is 64 bits (`5ull` is now `u64`, was `u32`).
  Regenerated bindings can change such a constant's type; code that cast
  it to get the right answer keeps working, and code that relied on the old
  type (`const five: u32 = c::FIVE;` for that `5ull`) is refused until it casts.
- Two functions given one link name, by `![no_mangle]` or `![symbol]`, are
  refused (`E0253`). They compiled, and a call of either ran only one of
  them; with two overloads of one name it got the wrong arguments too.
- A Windows program has 8 MiB of stack for its main thread and for each thread
  started with no size of its own, whichever linker links it. It had 1 or 2 MiB,
  by the linker's default.
- A flag that takes no value is refused with one: `--locked=true` was ignored,
  and the build ran as though `--locked` had not been written.

### Fixed

- `cryo fetch` fetches a git commit the lock names when this machine's cached
  copy of the repository is older than the commit, as after pulling a
  colleague's `cryo update`. It failed, and said to run `cryo fetch`.
- `import vendor::Name as alias;` imports the library; it was refused, naming
  no module (E0502).
- Two pre-releases of one version order number by number: `1.0.0-rc.10` is
  above `1.0.0-rc.9`, and was below it. The requirement `=1.0.0-rc.1` accepts
  that pre-release alone; it accepted later ones, and the release, too.
- A global initialized with a function's name, alone or inside an array or
  struct literal (`mut handlers: [(i32) -> void; 4] = [unhandled; 4];`), holds
  the address as static data. It was filled in by code run at startup, so a
  freestanding program refused it (`E0648`) and a thread-local one too (`E0646`).
  The literal of a struct with no fields is static data as well.
- A call of a `![no_mangle]` or `![symbol]` function from another module links;
  it named a symbol nothing defined.
- The link line names every `[link]` section's static archives before any
  system library, so a library an archive calls is found, and a program is
  linked again when one of its archives changes.
- `cryo build --no-link` takes a program whose entry file declares no `main`.
- A struct literal with a wide array field (16 KiB and more) beside another
  array no longer runs the build out of memory.
- An argument of a method found through `Deref` is typed by the method's
  parameter; `text as u8* + 2` reads `*` as part of the type; a struct literal
  may be written with an alias's name; and `this` in a `&this` method is a
  reference wherever one is declared.
- `cryo build main.cryo -o main.ll` writes the IR its optimization level gives;
  `--release` changed nothing in it.
- On Windows a program that defines its own `__cryo_alloc` or
  `__cryo_dealloc` links even when it, or the standard library, calls
  `__cryo_out_of_memory`; the runtime's definitions collided with the
  program's.
- On Windows a `![weak]` function gives way to another module's definition of
  its link name. The program failed at the link with a `multiple definition`.
- A C function's array parameter (`unsigned short state[3]`, as glibc declares
  `erand48`) is imported as the pointer C passes. It was imported as an array
  passed by value, so the function read its address from the elements. One
  with no length (`int values[]`, `char *const argv[]`) was a `void*`.
- A `cryo fetch` that cannot write `cryoconfig.lock` fails. It reported the
  error and then success.
- A writable pointer to a function pointer is written `mut ((i32) -> void)*`,
  and `cryo vendor` writes C's `void (**)(int)` that way; it wrote a form
  the parser refused.
- Importing `<stdio.h>`, or one header in two modules, no longer warns
  `W0011` once per function: two declarations of a C function clash only
  when C passes them differently, and a clash in an imported header is
  reported at the `extern module` statement.
- `cryo check`, `cryo interpret` and the editor refuse a thread-local
  initialized by a value computed at program start (`E0646`), and a
  freestanding program's global so initialized (`E0648`), as a build does;
  they accepted both.
- The installers replace an install while a program of it runs, and leave it
  as it was when they cannot put the new one in its place. On Windows,
  installing over a running `cryolsp.exe`, as an editor keeps one, failed and
  could leave the install without most of its files.
- `std::ffi::libc`'s wide-character functions (`mbtowc`, `wctomb`,
  `mbstowcs`, `wcstombs`) take a 16-bit `wchar_t` on Windows, as C declares
  them there; they took a 32-bit one on every OS.

## [1.0.0] - 2026-12-07

Cryo 1.0, the first stable release: a statically typed, compiled systems
language with a self-hosted compiler, a standard library written in Cryo,
and one `cryo` command that builds, runs and tests a project.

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
status 101. Under the unwinding strategy, a panic releases the live locals
of every frame it leaves, whether it is raised by a call, an index, a `*`
through `Deref`, an overloaded operator or a lambda's body.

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
  cover every value at every depth, in generic enums as in any other; a
  match that leaves one out is refused (E0405), naming each missing pattern
  and suggesting an arm for it. A range pattern written `a..b` is refused
  (E0113) with a fix that writes `a..=b`; in an expression, `a..b` is
  half-open.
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
- `main` takes no parameters and returns `i32` or nothing; one that returns
  nothing exits with 0. A synchronous `main` may also take the C entry
  point's `(argc: i32, argv: string*)`. The command line and the environment
  are read through `std::env` in either form. Any other signature is refused
  (E0365) with a help line showing an accepted one.
- f-strings: `f"{name}: {count:>5}"`, formatted through `Display`, or
  `Debug` with `{value:?}`.
- `?` to pass an error on, `??` to supply a default for an `Option`, and the
  `|>` and `<|` pipelines.
- `extern "C"` declarations, as a block or one function at a time
  (`extern function f(...);`), C header import
  (`extern module c := "C" { #include <stdio.h> }`, one translation unit per
  block), `![repr(C)]`, callbacks, and inline assembly.
- Freestanding programs (`no_runtime = true`) run with nothing before
  `main`, so a global there is initialized by a constant; one computed at
  program start is refused (E0648).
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
  operating system's), logging. `std::sys::exit` flushes buffered output
  before the process ends.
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
  `Array.remove`, `unreachable`, `todo`, ...) reports the caller's line.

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
- A VS Code extension, `cryo-analyzer-1.0.0.vsix`, attached to the
  release.
- Building from source takes the pinned compiler that bootstraps it
  (`bin/cryo`, `bin/cryo.exe`) from a local cache or from the repository's
  `pins` release, checked against the sha256 its committed sidecar names;
  `./install.sh --dev` puts it in place the same way.

### Install

- `install.sh` (Linux) and `install.ps1` (Windows) install into `~/.cryo` or
  `%USERPROFILE%\.cryo`, check that programs can be linked, and offer to
  install a C toolchain when they cannot. They replace or remove a directory
  only when it is empty or holds a Cryo install. `install.sh` needs `curl`.
- A `.deb` for Debian and Ubuntu, and a per-user `.msi` for Windows.
- The Linux compiler is one static binary; the release ships the licence
  notices of the libraries linked into it, and
  `cryo-1.0.0-linux-x86_64-relink.tar.gz`, the static `cryo` and `cryolsp`
  linked with everything but glibc and the link line that finishes them, so
  they can be linked against another glibc, as its licence (LGPL-2.1)
  provides.
- The Windows binaries are not code-signed, so SmartScreen warns before the
  MSI or a downloaded `cryo.exe` runs: choose **More info**, then **Run
  anyway**. The README and the install page say so, and say that there is
  no macOS or ARM64 build yet.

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

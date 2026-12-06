<div align="center">
  <img src="./assets/cryo-logo-1.png" alt="Cryo" width="180"/>
  <h1>The Cryo Programming Language</h1>
  <p><i>A statically typed, compiled systems language with a self-hosted compiler and an LLVM 20 backend.</i></p>
  <h3><b>1.0.0-rc.1</b> (release candidate)</h3>
  <p>
    <a href="https://github.com/jakelequire/CryoLang/actions/workflows/ci.yml?query=branch%3Amain"><img src="https://github.com/jakelequire/CryoLang/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"/></a>
  </p>
</div>

---

```cryo
namespace Hello;

import std::fmt;

function main() -> int {
    fmt::println("Hello, world!");
    return 0;
}
```

Cryo is a systems language with explicit control over memory and data layout,
no garbage collector, and the constructs that keep larger programs manageable:
generics, enums with payloads, pattern matching, traits, modules, `async` and
`await`. Generics are monomorphised, so they compile to the code you would
write by hand for each type.

The compiler is written in Cryo and builds itself: `bin/cryo`, a committed
compiler, builds the compiler in `compiler/src`, and that compiler rebuilding
itself gives byte-identical output on Linux and Windows. The standard library,
the language server, the formatter and the test tools are written in Cryo too.

**What 1.0 checks.** Ownership, moves and destructors are checked at compile
time; borrowing is designed and documented, and its enforcement arrives in 1.x.
Until then a program can keep a reference past its owner, change a value while
a reference to it is read, and use a raw pointer outside `unsafe`.
[Section 15.5 of the reference](./docs/cryo.md#155-memory-safety) lists exactly
what is checked and what is left to the author.

The language reference is [`docs/cryo.md`](./docs/cryo.md). This README is a
short tour plus the install and build instructions.

---

## Table of Contents

- [Installing](#installing)
- [A first project](#a-first-project)
- [Language tour](#language-tour)
- [The `cryo` command](#the-cryo-command)
- [Project configuration](#project-configuration)
- [Standard library](#standard-library)
- [Editor support](#editor-support)
- [Building from source](#building-from-source)
- [Repository layout](#repository-layout)
- [Status](#status)
- [License](#license)

---

## Installing

Cryo runs on **x86-64 Linux** and **x86-64 Windows**. There is no macOS or
ARM64 build.

The installers download a release from GitHub; while only pre-releases exist,
they take the newest pre-release. They install `cryo`, the `cryolsp` language
server, the standard library and the runtime into `~/.cryo`
(`%USERPROFILE%\.cryo` on Windows) and add its `bin` to your `PATH`.

**Linux:**
```bash
curl -fsSL https://cryolang.org/install.sh | bash
```

**Windows** (PowerShell):
```powershell
irm https://cryolang.org/install.ps1 | iex
```

The Windows binaries are not code-signed, so SmartScreen may warn before the
MSI or the installer script runs.

A compiled program is linked by a C toolchain. The installer builds and runs a
test program with the installed compiler, and if that fails it offers to
install what is missing: `gcc` and the C library headers through your package
manager on Linux, llvm-mingw for your user through `winget` on Windows. Run the
same check again with `~/.cryo/install-dependencies.sh`
(`install-dependencies.ps1` on Windows). A build that finds no C toolchain
stops with error E0705, which names that command.

Each release also ships:

- **Debian / Ubuntu:** `cryo_<version>-1_amd64.deb`.
  `sudo apt install ./cryo_<version>-1_amd64.deb` installs into `/usr/lib/cryo`,
  links `cryo` and `cryolsp` into `/usr/bin`, and pulls in `gcc` and the C
  library headers.
- **Windows:** `cryo-<version>-windows-x86_64.msi`, a per-user install with a
  setup wizard. It asks for the install location (`%USERPROFILE%\.cryo` by
  default) and whether to install llvm-mingw when no C toolchain is found, then
  reports whether programs can be linked.
- **VS Code:** `cryo-analyzer-<version>.vsix`, the editor extension (see
  [Editor support](#editor-support)).

Open a new shell and run `cryo version --verbose`. It names the binary that
ran and the standard library it uses, so it tells you which install is on your
`PATH`.

Running the installer again upgrades: the new tree replaces the old one. It
only replaces or removes a directory that is empty or holds a Cryo install. To
install a given version, or to uninstall (the install, its `PATH` entry and the
libraries it built in your cache):

```bash
curl -fsSL https://cryolang.org/install.sh | bash -s -- --version=1.0.0-rc.1
curl -fsSL https://cryolang.org/install.sh | bash -s -- --uninstall
```
```powershell
& ([scriptblock]::Create((irm https://cryolang.org/install.ps1))) -Version 1.0.0-rc.1
& ([scriptblock]::Create((irm https://cryolang.org/install.ps1))) -Uninstall
```

A release archive you downloaded yourself installs with
`install.sh --archive=FILE` or `install.ps1 -Archive FILE`.

An install is read-only. It ships the standard library prebuilt for the
default profiles; any other build of it a program needs (another panic
strategy, say) is built once into your cache (`~/.cache/cryo/archives`,
`%LOCALAPPDATA%\cryo\archives`).

---

## A first project

```bash
cryo init hello
cd hello
cryo run
```

`cryo init` asks for the project name, source directory, output directory and
target type; Enter accepts each default. It writes `hello/cryoconfig` and
`hello/src/main.cryo`, and `cryo run` builds and runs it:

```
Building hello [debug]: 1 local, 74 std module(s)
Hello, world!
```

`cryo build` writes the program to `build/hello` (`build/hello.exe` on
Windows); intermediate files go under `build/target/<profile>/`. Both commands
build the `debug` profile (no optimisation, debug info, overflow checks) unless
you pass `--release`, which builds the optimised `release` profile.

---

## Language tour

Each program below is complete: it compiles and runs as shown with the current
compiler. Every construct has its own section in [`docs/cryo.md`](./docs/cryo.md).

### Variables

```cryo
namespace Tour::Variables;

import std::fmt;

function main() -> int {
    const name: string = "Cryo";   // immutable
    mut counter: i32 = 0;          // mutable
    counter = counter + 1;
    const inferred = 40 + 2;       // the initialiser's type, i32
    fmt::println(f"{counter} {inferred}");
    fmt::printf("%s\n", name);
    return 0;
}
```

A binding without a type takes its initialiser's type; inference never looks
further than that. A string literal is a `string`, the C string, unless
another type is asked for: `const word: Str = "Cryo";` makes it a `Str`, the
standard library's text view.

### Control flow

```cryo
namespace Tour::ControlFlow;

import std::fmt;

function sign(x: i32) -> Str {
    if (x > 0) { return "positive"; }
    else if (x < 0) { return "negative"; }
    return "zero";
}

function main() -> int {
    for (i in 0..3) {
        fmt::println(f"{i} is {sign(i - 1)}");
    }

    mut n: i32 = 7;
    loop {
        if (n == 1) { break; }
        n = n % 2 == 0 ? n / 2 : 3 * n + 1;
    }

    const parity: Str = match (n % 2) {
        0 => { "even" }
        _ => { "odd" }
    };
    fmt::println(f"settled at {n}, which is {parity}");
    return 0;
}
```

`0..3` is half-open (0, 1, 2) and `0..=3` includes its end.

### Structs and methods

```cryo
namespace Tour::Structs;

import std::fmt;

type struct Rectangle {
    width: i32;
    height: i32;

    static new(width: i32, height: i32) -> Rectangle {
        return Rectangle { width: width, height: height };
    }

    area(&this) -> i32 {
        return this.width * this.height;
    }

    scale(mut &this, factor: i32) -> void {
        this.width = this.width * factor;
        this.height = this.height * factor;
    }
}

function main() -> int {
    mut rectangle: Rectangle = Rectangle::new(3, 4);
    rectangle.scale(2);
    fmt::println(f"area {rectangle.area()}");
    return 0;
}
```

A struct's methods are written in its body. `&this` borrows the value,
`mut &this` borrows it writably, and a `static` method has no receiver.

### Enums and pattern matching

```cryo
namespace Tour::Enums;

import std::fmt;

type enum Shape {
    Circle(f64);
    Rectangle(f64, f64);
    Point;
}

function describe(shape: Shape) -> void {
    match (shape) {
        Shape::Circle(radius) => { fmt::println(f"circle of radius {radius}"); }
        Shape::Rectangle(width, height) => { fmt::println(f"{width} by {height} rectangle"); }
        Shape::Point => { fmt::println("a point"); }
    }
}

function grade(score: i32) -> Str {
    return match (score) {
        90..=100 => { "A" }
        75..=89 => { "B" }
        _ => { "C" }
    };
}

function main() -> int {
    describe(Shape::Circle(1.5));
    describe(Shape::Rectangle(2.0, 3.0));
    describe(Shape::Point);
    fmt::println(grade(91));
    return 0;
}
```

A `match` must cover every case; a missing variant is a compile error that
names it. A range pattern is written `a..=b` and includes both ends.

### Traits and generics

```cryo
namespace Tour::Traits;

import std::fmt;

type trait Describe {
    describe(&this) -> String;
}

type struct Dog {
    name: String;
}

implement trait Describe for Dog {
    describe(&this) -> String {
        return f"a dog called {this.name}";
    }
}

implement trait Describe for i32 {
    describe(&this) -> String {
        return f"the number {*this}";
    }
}

function show<T>(value: &T) -> void where T: Describe {
    fmt::println(f"{value.describe()}");
}

function largest<T>(values: &Array<T>) -> Option<T> where T: Ord + Copy {
    mut best: Option<T> = Option::None;
    for (value in values.iterate_references()) {
        best = match (best) {
            Option::Some(current) => { Option::Some(current > *value ? current : *value) }
            Option::None => { Option::Some(*value) }
        };
    }
    return best;
}

function main() -> int {
    const dog: Dog = Dog { name: String::from("Rex") };
    const seven: i32 = 7;
    show(&dog);
    show(&seven);
    const numbers: Array<i32> = [3, 9, 4];
    fmt::println(f"{largest(&numbers).unwrap()}");
    return 0;
}
```

### Ownership

```cryo
namespace Tour::Ownership;

import std::fmt;

type struct Buffer {
    label: String;
}

implement trait Drop for Buffer {
    drop(mut &this) -> void {
        fmt::println(f"releasing {this.label}");
    }
}

function consume(buffer: Buffer) -> void {
    fmt::println(f"consuming {buffer.label}");
}

function main() -> int {
    const first: Buffer = Buffer { label: String::from("first") };
    const second: Buffer = Buffer { label: String::from("second") };
    consume(first);          // `first` moves into the call and is released there
    fmt::println(f"back in main, still holding {second.label}");
    return 0;                // `second` is released here
}
```

A value that owns something is released exactly once, when its owner goes out
of scope. Using `first` after the call is a compile error that points at the
move.

### Errors

```cryo
namespace Tour::Errors;

import std::fmt;

type enum ParseError {
    Empty;
    NotANumber(String);
}

function parse_positive(text: Str) -> Result<i64, ParseError> {
    if (text.is_empty()) { return Result::Err(ParseError::Empty); }
    match (text.parse::<i64>()) {
        Result::Ok(value) => { return Result::Ok(value); }
        Result::Err(_) => { return Result::Err(ParseError::NotANumber(String::from(text))); }
    }
}

function sum(first: Str, second: Str) -> Result<i64, ParseError> {
    return Result::Ok(parse_positive(first)? + parse_positive(second)?);
}

function main() -> int {
    match (sum("40", "2")) {
        Result::Ok(total) => { fmt::println(f"total {total}"); }
        Result::Err(_) => { fmt::println("no total"); }
    }
    match (sum("40", "two")) {
        Result::Ok(total) => { fmt::println(f"total {total}"); }
        Result::Err(ParseError::NotANumber(text)) => { fmt::println(f"not a number: {text}"); }
        Result::Err(ParseError::Empty) => { fmt::println("empty"); }
    }
    return 0;
}
```

`?` returns an `Err` to the caller and unwraps an `Ok`.

### Collections and closures

```cryo
namespace Tour::Collections;

import std::fmt;
import std::collections::{ HashMap };

function main() -> int {
    const text: Str = "the cat and the hat";
    mut counts: HashMap<String, i32> = HashMap::new();
    for (word in text.split(" ")) {
        const count: mut &i32 = counts.get_or_insert(String::from(word), 0);
        *count = *count + 1;
    }
    const the: Str = "the";
    fmt::println(f"'the' appears {counts.get(the).unwrap_or(0)} times");

    const squares: Array<i32> = (1..=4).map((n: i32) -> i32 { return n * n; }).collect();
    fmt::println(f"{squares:?}");
    return 0;
}
```

### Modules

A project is a directory of files, each declaring its namespace. An import
names a module by that namespace. Items are public unless marked `private`
(visible only in their own module) or `internal` (visible only in their own
package).

```cryo
// src/geometry.cryo
namespace Shapes::Geometry;

type struct Point {
    x: f64;
    y: f64;

    static new(x: f64, y: f64) -> Point {
        return Point { x: x, y: y };
    }

    distance_to(&this, other: &Point) -> f64 {
        return (square(this.x - other.x) + square(this.y - other.y)).sqrt();
    }
}

private function square(value: f64) -> f64 {
    return value * value;
}
```

```cryo
// src/main.cryo
namespace Shapes;

import std::fmt;
import Shapes::Geometry::{ Point };

function main() -> int {
    const origin: Point = Point::new(0.0, 0.0);
    const corner: Point = Point::new(3.0, 4.0);
    fmt::println(f"{origin.distance_to(&corner)}");
    return 0;
}
```

### Calling C

```cryo
namespace Tour::Ffi;

import std::fmt;

extern "C" {
    function abs(value: i32) -> i32;
}

extern module c := "C" {
    #include <ctype.h>
}

function main() -> int {
    const absolute: i32 = abs(-5);
    const upper: i32 = c::toupper(97);
    fmt::println(f"{absolute} {upper as char}");
    return 0;
}
```

An `extern "C"` block declares C functions by hand. `extern module c := "C"`
reads a C header with libclang and binds its functions, structs, enums and
typedefs under `c::`.

### Tests

```cryo
![config(testing)]
namespace Tour::Tests;

import std::test::assert::{ expect_equal };
import std::test::{ TestError };

![test]
function addition_is_commutative() -> Result<(), TestError> {
    return expect_equal(1 + 2, 2 + 1);
}
```

`cryo test` finds every `![test]` function in the project, builds and runs
them; see [section 20 of the reference](./docs/cryo.md#20-testing).

---

## The `cryo` command

| Command | What it does |
| --- | --- |
| `cryo init [dir]` | Create a project: `cryoconfig` and `src/main.cryo`. |
| `cryo build [file\|dir]` | Build a project (the `debug` profile) or a single file. |
| `cryo build --release` | Build the optimised `release` profile. |
| `cryo build --opt-level=N` | Build at optimisation level `0` to `3`. |
| `cryo run` | Build the project and run it. |
| `cryo test [filter]` | Build and run the project's `![test]` functions. |
| `cryo check <file>` | Report a file's errors and warnings without generating code. |
| `cryo fmt [--check]` | Lay out the `.cryo` files below the current directory: indentation, trailing space and blank lines. |
| `cryo fetch` | Fetch the `[dependencies]` and write `cryoconfig.lock`. |
| `cryo update` | Resolve every dependency again, ignoring the lock file. |
| `cryo vendor` | Register a C library for `import vendor::Name`. |
| `cryo interpret <file>` | Run a file without compiling it (experimental; it stops at constructs it does not cover). |
| `cryo demangle <symbol>` | Decode a mangled Cryo symbol. |
| `cryo version` | Print the version (`--verbose`: the binary, the standard library, LLVM, the target). |

`cryo help` lists every command, and `cryo help <command>` shows its flags.

---

## Project configuration

A project is a directory with a `cryoconfig` file at its root:

```toml
[project]
project_name = "my_app"
target_type  = "executable"            # or "library"
source_dir   = "src"
entry_point  = "src/main.cryo"
output_dir   = "build"

[profile]
default = "debug"                      # or "release"; --release / --dev override it

[link]
system = ["sqlite3"]                   # system libraries, linked as -lsqlite3

[dependencies]
geometry = { git = "https://github.com/example/geometry.git", tag = "v0.1.0" }
```

A dependency is a git repository pinned by `version`, `tag`, `branch` or
`rev`. `cryo fetch` resolves them, writes `cryoconfig.lock` with each
dependency's commit and content hash, and caches the sources under
`$CRYO_HOME` (else `$XDG_CACHE_HOME/cryo`, else `~/.cache/cryo`). More targets
are declared with `[lib]` and `[[bin]]`. `cryo help config` lists every key,
and [section 23 of the reference](./docs/cryo.md#23-project-configuration-cryoconfig)
describes them.

---

## Standard library

The standard library is written in Cryo and ships with the compiler.
[`stdlib/README.md`](./stdlib/README.md) gives the module map,
[section 19 of the reference](./docs/cryo.md#19-the-standard-library) describes
each module, and [`docs/stdlib-api.txt`](./docs/stdlib-api.txt) lists every
declaration on one line.

| Module | What it holds |
| --- | --- |
| `core` | `Option`, `Result`, the `Error` trait, comparison, cloning, conversion, hashing, iterators, operator traits, slices |
| `alloc` | allocators, `Box`, `Rc`, `Arc`, arenas and pools |
| `collections` | `Array`, `HashMap`, `HashSet`, B-tree map and set, `Deque`, `BinaryHeap`, `Str` and `String` |
| `fmt` | `Display`, `Debug`, f-strings, `print` / `println` / `eprint` / `eprintln` |
| `io`, `fs`, `env`, `process` | readers and writers, files, directories and paths, the environment and arguments, child processes |
| `time`, `sync`, `thread`, `future` | durations and clocks; mutexes, atomics and channels; threads; the async executor and reactor |
| `net` | addresses, DNS, TCP and UDP; HTTP/1.1, HTTP/2, WebSocket and TLS |
| `encoding`, `hash`, `random`, `math`, `log`, `test` | JSON, YAML and TOML; SHA-1 and SHA-256; random numbers; float functions; logging; the test framework |
| `ffi`, `sys` | the C library, OpenSSL and system calls |

`net::http`, `net::http2`, `net::ws` and `net::tls` are **Preview**: they work
and are tested, and their shape may change in a 1.x release. `ffi`, `sys` and
`core::intrinsics` are **Unstable**. Everything else is Stable: it keeps its
name, signature and behaviour through 1.x.
[Section 25 of the reference](./docs/cryo.md#25-stability) states what 1.0
promises about the language, the library and the tools.

---

## Editor support

The VS Code extension, `cryo-analyzer-<version>.vsix`, is attached to each
release; install it with `code --install-extension cryo-analyzer-<version>.vsix`.
It runs the `cryolsp` an install puts on your `PATH` and gives diagnostics
(re-analysed as you type for a project whose analysis takes up to three
seconds, on save above that), hover, go to definition, references, rename,
completion, signature help, symbols, semantic highlighting, formatting and the
compiler's fixes as code actions. The language server analyses a project
together with the whole standard library, which takes several hundred
megabytes per open project, and a few gigabytes for a project as large as the
compiler. See [its README](./tools/CryoAnalyzer/README.md).

---

## Building from source

```bash
git clone https://github.com/jakelequire/CryoLang.git
cd CryoLang
make cryo              # build the compiler from compiler/src with the committed bin/cryo
make test-census       # run the test suites and check their counts
make selfhost-check    # the compiler rebuilds itself to identical bytes, Linux and Windows
make lsp               # build the language server into bin/
make help              # every target, and everything each one changes
```

`make install` (`./install.sh --dev`) links the repository's compiler and
standard library into your `PATH` instead of downloading a release.

The committed compiler, `bin/cryo`, is a Linux binary linked dynamically
against LLVM 20 (`libLLVM.so.20.1`, `libclang-20.so.20`) and glibc 2.38 or
newer. On Debian or Ubuntu, `llvm-20`, `clang-20` and `libclang-20-dev` run it;
rebuilding the compiler also needs `llvm-20-dev`, and a release build
(`make release`, one static binary) needs `libpolly-20-dev` and `libzstd-dev`
too. `make` and a C toolchain are needed in every case. On Windows,
`bin/cryo.exe` needs `LLVM-C.dll` and `libclang.dll` beside it, which
`scripts/fetch-windows-llvm.sh` downloads, and a mingw `gcc` for the link.
[`CONTRIBUTING.md`](./CONTRIBUTING.md) has the details. To report a security issue, see
[`SECURITY.md`](./SECURITY.md).

`make release` builds the release archives into `dist/`: the static Linux
tarball on Linux, the Windows zip on Windows; `make release-extension` packages
the VS Code extension. Pushing a tag `v<version>`, where the version is what
`scripts/build-release.sh version` prints, runs
[`.github/workflows/release.yml`](./.github/workflows/release.yml), which
builds and checks every artifact, installs the Linux ones, and publishes them
as a GitHub release.

---

## Repository layout

```
CryoLang/
+-- bin/            the committed compiler (Linux and Windows) that builds everything else
+-- compiler/       the compiler, written in Cryo
|   +-- docs/             its design notes: ABI, mangling, name resolution, async, roadmap
+-- stdlib/         the standard library
+-- runtime/        the runtime library every program links: entry, panics, checks
+-- tools/
|   +-- CryoLSP/          the language server
|   +-- CryoAnalyzer/     the VS Code extension
|   +-- CryoGate/         the repository's test and release gates
|   +-- CryoSmith/        a generator of random valid programs, and an interpreter
|   +-- CryoDocCoverage/  the standard library's documentation check
+-- docs/           the language reference, grammar, testing guide and stdlib index
+-- examples/       nineteen example projects
+-- tests/          unit, compile-fail and project tests
+-- scripts/        release and toolchain scripts (scripts/README.md)
```

---

## Status

1.0.0-rc.1 is the first release candidate for 1.0.0. The release notes are in
[CHANGELOG.md](./CHANGELOG.md).

Not in 1.0:

- Borrow checking, as described at the top of this file; the design is in
  section 15.5 of the reference.
- macOS and ARM64.
- Owning trait objects; a trait object is used through a reference.
- Storing or returning a capturing closure as a function type.
- `if let`, labelled `break`, and struct patterns in `match`.
- Backtraces on panic; debug information beyond function-level line tables.
- Asynchronous file and pipe I/O.
- `unsafe function` and `unsafe implement`.
- A package registry: dependencies come from git.

[`compiler/docs/roadmap.md`](./compiler/docs/roadmap.md) holds the work planned after 1.0.

---

## License

Licensed under the [Apache License 2.0](LICENSE).

Copyright 2025-2026 Jacob LeQuire.

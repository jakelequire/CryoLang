<div align="center">
  <img src="./assets/cryo-logo-1.png" alt="Cryo" width="180"/>
  <h1>The Cryo Programming Language</h1>
  <p><i>A statically typed, compiled systems language with a self-hosted compiler and an LLVM 20 backend.</i></p>
  <h3><b>1.1.0</b></h3>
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

The compiler is written in Cryo and builds itself: `bin/cryo`, a pinned
compiler, builds the compiler in `compiler/src`, and that compiler rebuilding
itself gives byte-identical output on Linux and Windows. The standard library,
the language server, the formatter and the test tools are written in Cryo too.

**What is checked.** Ownership, moves and destructors are checked at compile
time; borrowing is designed and documented, and its enforcement arrives in 1.x.
Until then a program can keep a reference past its owner, change a value while
a reference to it is read, and use a raw pointer outside `unsafe`.
[Section 15.5 of the reference](./docs/cryo.md#155-memory-safety) lists exactly
what is checked and what is left to the author.

The language reference is [`docs/cryo.md`](./docs/cryo.md), and
[Bring Up Your Own System](./docs/own-system.md) is a guide to an operating system
written in Cryo. This README holds the install and build instructions.

---

## Table of Contents

- [Installing](#installing)
- [A first project](#a-first-project)
- [The `cryo` command](#the-cryo-command)
- [Project configuration](#project-configuration)
- [Standard library](#standard-library)
- [Editor support](#editor-support)
- [Building from source](#building-from-source)
- [Repository layout](#repository-layout)
- [Status](#status)
- [Getting help](#getting-help)
- [License](#license)

---

## Installing

Cryo runs on **x86-64 Linux** and **x86-64 Windows** only. There is no macOS
or ARM64 build yet.

The installers download the newest release from GitHub. They install `cryo`, the `cryolsp` language
server, the standard library and the runtime into `~/.cryo`
(`%USERPROFILE%\.cryo` on Windows) and add its `bin` to your `PATH`.

**Linux:**
```bash
curl -fsSL https://cryolang.org/install.sh | bash
```

The command needs `curl`, which a fresh system or container may not have:

| Distribution | Install `curl` |
| --- | --- |
| Debian, Ubuntu | `sudo apt-get update && sudo apt-get install -y curl` |
| Fedora, RHEL | `sudo dnf install -y curl` |
| openSUSE | `sudo zypper install -y curl` |
| Arch | `sudo pacman -S --needed curl` |

**Windows** (PowerShell):
```powershell
irm https://cryolang.org/install.ps1 | iex
```

The Windows binaries are not code-signed, so Windows SmartScreen may stop the
MSI or a downloaded `cryo.exe` with "Windows protected your PC". To run it
anyway, choose **More info**, then **Run anyway**. A browser may also flag
the download as uncommon; keep it from the browser's download list.

On Linux, Cryo runs on a system with glibc 2.34 or newer and OpenSSL 3, such as
Ubuntu 22.04, Debian 12, Fedora or RHEL 9. LLVM is built into the compiler. The
`cryo` command reaches the package registry through OpenSSL, which is the
system's on Linux; Windows installs carry OpenSSL 4.1.

A program is linked with LLD, which comes with Cryo, and with the start files
and C library of a C toolchain on the machine. The installer builds and runs a
test program with the installed compiler, and if that fails it offers to
install what is missing: OpenSSL 3, `gcc` and the C library headers through your
package manager on Linux, llvm-mingw for your user through `winget` on Windows. Run the
same check again with `~/.cryo/install-dependencies.sh`
(`install-dependencies.ps1` on Windows). A build that finds no C toolchain
stops with error E0705, which names that command.

Each release also ships:

- **Debian / Ubuntu:** `cryo_1.1.0-1_amd64.deb`. Download it and install it
  with `apt`, which installs into `/usr/lib/cryo`, links `cryo` and `cryolsp`
  into `/usr/bin`, and pulls in `gcc`, the C library headers and OpenSSL 3:
  ```bash
  curl -fsSLO https://github.com/jakelequire/CryoLang/releases/download/v1.1.0/cryo_1.1.0-1_amd64.deb
  sudo apt install ./cryo_1.1.0-1_amd64.deb
  ```
- **Windows:** `cryo-<version>-windows-x86_64.msi`, a per-user install with a
  setup wizard. It asks for the install location (`%USERPROFILE%\.cryo` by
  default) and whether to install llvm-mingw when no C toolchain is found, then
  reports whether programs can be linked.
- **VS Code:** `cryo-analyzer-<version>.vsix`, the editor extension (see
  [Editor support](#editor-support)).

Open a new shell and run `cryo version --verbose`. It names the binary that
ran and the standard library it uses, so it tells you which install is on your
`PATH`.

`cryo upgrade` replaces the install with the newest release once it has
downloaded it and checked its SHA-256, and `cryo upgrade --check` only says
whether there is one. Cryo never looks for a release unless you run that. An
install the `.deb` or the MSI made is upgraded by installing the newer one, and
the command says how.

Running the installer again upgrades too. It only replaces or removes a
directory that is empty or holds a Cryo install. To install a given version, or
to uninstall (the install, its `PATH` entry and the
libraries it built in your cache):

```bash
curl -fsSL https://cryolang.org/install.sh | bash -s -- --version=1.1.0
curl -fsSL https://cryolang.org/install.sh | bash -s -- --uninstall
```
```powershell
& ([scriptblock]::Create((irm https://cryolang.org/install.ps1))) -Version 1.1.0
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

`cryo init` asks nothing. It creates `hello/` and writes `hello/cryoconfig`,
`hello/src/main.cryo` and a `.gitignore`, naming the project after the
directory (`--name <name>` names it yourself). `cryo init` with no directory
scaffolds the current one, and `cryo init --library` scaffolds a library
instead. `cryo run` builds and runs it:

```
Building hello [debug]: 1 local, 74 std module(s)
Hello, world!
```

`cryo build` writes the program to `build/hello` (`build/hello.exe` on
Windows); intermediate files go under `build/target/<profile>/`. Both commands
build the `debug` profile (no optimisation, debug info, overflow checks) unless
you pass `--release`, which builds the optimised `release` profile.

To learn the language, take the tour at [cryolang.org/learn](https://cryolang.org/learn).

---

## The `cryo` command

| Command | What it does |
| --- | --- |
| `cryo init [dir]` | Create a project in `dir` (default: the current directory): `cryoconfig`, `src/main.cryo` and `.gitignore`. `--library` makes a library; `--name` names it. |
| `cryo build [file\|dir]` | Build a project (the `debug` profile) or a single file. |
| `cryo build --release` | Build the optimised `release` profile. |
| `cryo build --opt-level=N` | Build at optimisation level `0` to `3`. |
| `cryo run [-- arguments]` | Build the project and run it, giving the program the arguments. |
| `cryo test [filter]` | Build and run the project's `![test]` functions. |
| `cryo check <file>` | Report a file's errors and warnings without generating code. |
| `cryo expand <file>` | Print a file with every macro call filled in. |
| `cryo fmt [--check]` | Lay out the `.cryo` files below the current directory: indentation, trailing space and blank lines. |
| `cryo add <name>` | Add a package of the registry to the project, and fetch it. |
| `cryo remove <name>` | Take a dependency out of the project. |
| `cryo fetch` | Fetch the `[dependencies]` and write `cryoconfig.lock`. |
| `cryo update` | Resolve every dependency again, ignoring the lock file. |
| `cryo pkg` | Search the package registry (`search`, `info`), and show the project's packages (`tree`, `outdated`). |
| `cryo pkg publish` | Put a library on the registry, once signed in with `cryo pkg login`; `cryo help pkg` lists what its owners can do there. |
| `cryo vendor` | Register a C library for `import vendor::Name`. |
| `cryo upgrade` | Replace this install with the newest release of Cryo (`--check`: only say whether there is one). |
| `cryo interpret [file\|directory]` | Run a file or a project without compiling it, calling C where it does, checking memory as it goes (experimental; it stops at what it does not cover, such as inline assembly). |
| `cryo demangle <symbol>` | Decode a mangled Cryo symbol. |
| `cryo version` | Print the version (`--verbose`: the binary, the standard library, LLVM, the target). |

`cryo help` lists every command, and `cryo help <command>` shows its flags.

`cryo` runs the compiler, `cryoc`, which is installed beside it. `cryoc` takes
the same commands except those that work on a project's dependencies or on the
install (`init`, `add`, `remove`, `fetch`, `update`, `pkg`, `upgrade`), and
never uses the network.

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

A dependency is a git repository at a `tag`, `branch` or `rev`, a directory
(`path`), or a package of the registry at a version requirement
(`name = "^0.1"`, which `cryo add name` writes). `cryo fetch` resolves and
downloads them, writes `cryoconfig.lock` with each dependency's version and
content hash, and caches the sources under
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
seconds, on save above that), hover, go to definition, type and
implementations, references, call hierarchy, rename across a project's
programs and tests, completion with the `import` of names you have not
imported, signature help, symbols, semantic highlighting, folding, formatting
and the compiler's fixes as code actions. It builds and runs programs and
single tests, lists the errors of a build in Problems, and knows the sections
and keys of a `cryoconfig`. The language server analyses a project
together with the whole standard library, which takes about 300 megabytes for
the first open project and 100 to 200 for each one after it, and about two
gigabytes for a project as large as the compiler. See [its README](./tools/CryoAnalyzer/README.md).

Other editors can use the same server. The setups for Vim, Neovim, Helix and
Emacs, and what any other editor needs to know, are in
[tools/editors](./tools/editors/README.md).

---

## Building from source

```bash
git clone --filter=blob:none https://github.com/jakelequire/CryoLang.git
cd CryoLang
make cryo              # build the compiler and the cryo tool with the pinned bin/cryo
make test-census       # run the test suites and check their counts
make selfhost-check    # the compiler rebuilds itself to identical bytes, Linux and Windows
make lsp               # build the language server into bin/
make help              # every target, and everything each one changes
```

`make install` builds both programs and puts them in `/usr/local`, with a link
to this checkout's standard library (`./install.sh --dev`), instead of
downloading a release.

The pinned compiler, `bin/cryo`, is a Linux binary linked dynamically
against LLVM 20 (`libLLVM.so.20.1`, `libclang-20.so.20`) and glibc 2.38 or
newer. On Debian or Ubuntu, `llvm-20`, `clang-20` and `libclang-20-dev` run it;
rebuilding the compiler also needs `llvm-20-dev`, and a release build
(`make release`, whose compiler holds LLVM) needs `libpolly-20-dev` and
`libzstd-dev` too. The `cryo` tool links OpenSSL (`libssl-dev`), and building it
the first time downloads the two packages it uses. `make` and a C toolchain are
needed in every case. The first build also makes the linker, `lib/lld/ld.lld`,
from LLD's sources, which it downloads; that takes `curl`, a C++ compiler and
`libzstd-dev` and `zlib1g-dev`. `make test` also makes musl, the C library of
the programs it builds for `x86_64-unknown-linux-musl`; on Windows run
`scripts/build-musl.sh` once in Git Bash for it. On Windows,
the pinned compiler `bin/cryoc.exe` needs `LLVM-C.dll` and `libclang.dll`
beside it, and the pinned tool `bin/cryo.exe` OpenSSL's two DLLs, which
`scripts/fetch-windows-llvm.sh` downloads, with LLD, and `make pin` places
there, and a mingw `gcc` for the link, with OpenSSL (MSYS2's `mingw-w64-x86_64-openssl`).
[`CONTRIBUTING.md`](./CONTRIBUTING.md) has the details. To report a security issue, see
[`SECURITY.md`](./SECURITY.md).

`make release` builds the release archives into `dist/`: the Linux
tarball on Linux, the Windows zip on Windows; `make release-linux-aarch64` builds
the tarball for ARM64 on x86-64 Ubuntu 24.04, and `make release-extension` packages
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
|   +-- CryoTool/         the `cryo` tool, which runs the compiler
|   +-- CryoLSP/          the language server
|   +-- CryoAnalyzer/     the VS Code extension
|   +-- editors/          Cryo in Vim, Neovim, Helix, Emacs, and any client of the server
|   +-- CryoGate/         the repository's test and release gates
|   +-- CryoSmith/        a generator of random valid programs, and an interpreter
|   +-- CryoDocCoverage/  the standard library's documentation check
+-- docs/           the language reference, grammar, guides to testing and to a system of
|                   your own, and the stdlib index
+-- examples/       nineteen example projects
+-- tests/          unit, compile-fail and project tests
+-- scripts/        release and toolchain scripts (scripts/README.md)
```

---

## Status

1.1.0 is the newest release. It adds the package registry to `cryo`, lets a
package bring the C library it binds, and splits the compiler from the `cryo`
command. The release notes are in [CHANGELOG.md](./CHANGELOG.md).

Not in it yet:

- Borrow checking, as described at the top of this file; the design is in
  section 15.5 of the reference.
- macOS and ARM64.
- Owning trait objects; a trait object is used through a reference.
- Storing or returning a capturing closure as a function type.
- Asynchronous file and pipe I/O.
- `unsafe function` and `unsafe implement`.

[`compiler/docs/roadmap.md`](./compiler/docs/roadmap.md) holds the work planned next.

---

## Getting help

Ask a question, or report something that does not work, in the
[issue tracker](https://github.com/jakelequire/CryoLang/issues).
[CONTRIBUTING.md](./CONTRIBUTING.md) says how to work on Cryo.

---

## License

Licensed under the [Apache License 2.0](LICENSE).

Copyright 2025-2026 Jacob LeQuire.

# Contributing to Cryo

Thanks for your interest in Cryo. Releases follow semantic versioning;
section 25 of `docs/cryo.md` says what a 1.x release keeps stable.

## Repository layout

| Directory | Status |
|---|---|
| `compiler/` | Self-hosted compiler (written in Cryo). **Active.** |
| `stdlib/` | Standard library (written in Cryo). **Active.** |
| `tools/CryoTool/` | The `cryo` tool: the commands that set up a project and fetch its dependencies, and the launcher of the compiler, `cryoc`. Built via `make cryo`. **Active.** |
| `tools/CryoLSP/` | Language Server Protocol implementation. Built via `make lsp`. **Active.** |
| `tools/CryoAnalyzer/` | VS Code extension front-end for `cryolsp`. Built and installed via `make install-lsp`. **Active.** |
| `tools/editors/` | Cryo in editors other than VS Code: the setups for Vim, Neovim, Helix and Emacs, and how any editor uses `cryolsp`. **Active.** |

## Building

```bash
make cryo                # build the compiler and the tool (compiler/build/cryoc and cryo) with bin/cryo
make test-census         # the unit, compile-fail and project suites, counts checked
make check-fast          # the test tools' own tests and the pins' integrity
make verify              # every gate at once; with a baseline, proves what a change moved
make selfhost-check      # the compiler rebuilds itself to identical bytes, Linux and Windows
make help                # every target, and everything each one changes
```

`make install` builds `cryo` and `cryoc` and puts them in `/usr/local`, with a
link to the checkout's standard library (`./install.sh --dev`). `docs/testing.md` says how to add a test
and what each gate proves.

### Pinned binaries (`bin/cryo`, `bin/cryoc`)

`bin/cryoc` (and `bin/cryoc.exe` on Windows) is a known-good self-hosted
compiler, and `bin/cryo` (`bin/cryo.exe`) the `cryo` tool that runs it from
its own directory: the tool fetches the packages a build needs, and hands
every compiling command to the compiler beside it. Every build target -
`make cryo`, `make selfhost-check`, `make test` - drives off these pins.
There is no longer a path back to a C++ bootstrap: the compiler is the pin,
and the pin is the compiler.

A pin's sidecar, `bin/<program>.pin.txt` (`bin/cryo.pin.txt`,
`bin/cryoc.exe.pin.txt`, ...), is committed
and names the pin by its sha256. The binary itself is published as an asset
of the repository's `pins` release. When the pin in `bin/` is missing or is
not the one its sidecar names, `make` puts the right one in place
(`scripts/fetch-pin.sh`, or `scripts/fetch-pin.ps1` on Windows). It takes the
pin from the local cache when the pin is there (`~/.cache/cryo/pins`, or
`%LOCALAPPDATA%\cryo\pins`), and otherwise downloads the release asset and
checks its sha256. Every pin seen is kept in the cache, so a checkout
bootstraps offline with any pin it has had. `CRYO_PIN_CACHE` names another
cache, and `CRYO_PIN_URL` another place to download from.

The pins committed before the release assets are still in the history. Clone
without downloading the history's old binaries:

```bash
git clone --filter=blob:none https://github.com/jakelequire/CryoLang.git
```

The pin is **stale** by design - it understands the dialect of `compiler/src/`
at the moment it was committed, nothing more. When `compiler/src/` adopts new
parser syntax or codegen behaviour that the pinned binary can't represent,
`make cryo` errors out and you'll need to refresh the pin (or roll back).

To refresh the pin:

```bash
make cryo                # build the next-generation compiler via the current pin
make pin                 # refresh the four pins (bin/cryo, bin/cryoc and their .exe), host-aware
```

then publish each pin under the asset name `fetch-pin` gives it, before
committing the sidecars that name them:

```bash
for pin in bin/cryo bin/cryoc bin/cryo.exe bin/cryoc.exe; do
    mkdir -p dist; cp "$pin" "dist/$(scripts/fetch-pin.sh --asset "$pin")"
    gh release upload pins "dist/$(scripts/fetch-pin.sh --asset "$pin")"
done
git add bin/*.pin.txt
git commit -m "Refresh the pinned compilers"
```

Refresh **only** when `compiler/src/` has actually adopted something the
existing pin can't handle. Do not refresh just because a new build exists -
the pin is for compatibility, not freshness.

### Where the runtime lands

The runtime (`runtime/`) is one project, whose code for one system is in
`runtime/platform/<system>/`, and nothing builds it ahead of time:
the compiler that links a program builds that program's configuration of it
on first use - freestanding, hosted under abort, or hosted under unwind - into
`runtime/.bin/<triple>/<configuration>/<key>/libcryort.a`.  The key is that
compiler's own bytes, every runtime source, the target and the configuration,
so an edit under `runtime/`, a rebuilt compiler or another target names a
directory of its own, and a stale archive is never linked.  Each use rewrites
the directory's `last-use`, and a build that makes a new archive removes the
least recently used beyond six per configuration.

`CRYO_RUNTIME` names a runtime source tree to use instead of the one beside
the compiler.

`file` on the archive does not tell you which target it holds - it prints
`current ar archive` either way. Check a member, `Sys.o`, which every
configuration has, in one key's directory (`ls` the configuration's directory
for the keys):

```bash
ar p runtime/.bin/x86_64-pc-linux-gnu/hosted-unwind/<key>/libcryort.a Sys.o | file -
```

## Getting help

Ask a question, or report something that does not work, in the
[GitHub issue tracker](https://github.com/jakelequire/CryoLang/issues).

## Filing issues

Use the GitHub issue tracker. The bug-report template asks for:

- `cryo version --verbose` output.
- Your OS, and how you installed Cryo.
- The smallest program that shows the problem.

## Submitting changes

1. Fork the repo and branch off `main`.
2. Make your change.
3. Run `make check-fast` and `make test-census`. For a change to the
   compiler, the standard library or the runtime, run `make verify` and
   `make selfhost-check` too: the compiler must still rebuild itself to
   identical bytes. CI runs only on `main`, so these local runs are the
   checks a branch gets.
4. Open a pull request using the template, and explain *why* in the
   description.

## Style

- Fix the root cause, not the symptom.
- A struct's methods go in its body; `implement` blocks are for traits, for
  enum methods, and for a type split across files.
- Names are written out in full: `declaration`, not `decl`.
- If the compiler needs a feature the committed `bin/cryo` lacks, land the
  compiler change first, refresh the pin with `make pin`, then use the
  feature.

## Limitations worth knowing

- The standard library is found by `--stdlib`, `$CRYO_STDLIB`,
  `$CRYO_HOME/stdlib`, the directory beside the binary, the project's
  `stdlib_root`, then `<project>/../stdlib`, in that order
  (`cryo help stdlib`).
- Packages are published to the registry with the `cryopkg` program; `cryo`
  finds, adds and downloads them.
- Cross-compilation is between x86-64 Linux and x86-64 Windows only.
  Either host compiles for the other with `--target=<triple>`; linking a
  Windows program on Linux needs mingw-w64.
- On Windows, `process::Command` cannot deliver signals other than `kill`
  and, to a process group, `interrupt`.

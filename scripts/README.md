# scripts/

One line per script: what it does, and who calls it. `make help` lists the
targets; this lists what is behind them.

A script with no caller in the Makefile, CI or another script is deleted. A
one-off codemod lands in the commit that ran it and is deleted in the next
one; the history keeps it.

Every gate is a `cryogate` subcommand (`tools/CryoGate`); none is a script.

## Release

| script | what it does | called by |
|---|---|---|
| `build-release.sh` | Builds and stages the Linux tarball (static `cryoc` and `cryolsp`, a `cryo` that loads the system's OpenSSL, each stamped, and LLD; `--dynamic` for a local test tarball no release ships), the one for ARM64 (`linux-aarch64`, cross-built on x86-64) or the Windows zip under `dist/`, marks the stdlib and runtime trees shipped, then smokes it with `cryogate release-smoke`; or, with `extension`, packages `tools/CryoAnalyzer` as a `.vsix` at the release's version; or, with `version`, prints that version | `make release`, `make release-linux`, `make release-linux-aarch64`, `make release-windows`, `make release-extension`, CI, release |
| `build-deb.sh` | Packages a Linux release tarball as `dist/cryo_<version>-<revision>_<amd64 or arm64>.deb`: the tree in `/usr/lib/cryo`, `/usr/bin` links, the C toolchain as a dependency (and shared LLVM's, named `-dynamic`, for a `--dynamic` tarball) | release, the user |
| `build-msi.sh` | Packages the Windows release zip as a per-user MSI with wixl (`packaging/cryo.wxs`, the wizard in `packaging/cryo-ui.wxs`, the dependency step's script `packaging/dependency-step.js`, the zip's tree harvested by wixl-heat) | release, the user |
| `check-msi.sh` | Judges a built MSI against its zip: the same files, the PATH actions inside the install transaction, the dependency step in the wizard (never in the install's own sequence, which runs with the Windows Installer service's environment), and the wizard's pages | release, the user |
| `user-setup.ps1` | Shipped at the root of every Windows install, and run as the installing user: adds the install's `bin` to the User PATH, and on removal takes it out and deletes the archives the install built in the user's cache | `install.ps1`, the MSI |
| `build-static-libclang.sh` | Builds libclang's C API, with the clang libraries it needs, as one archive under `.toolchains/libclang-static/` for the static Linux compiler (`[link.release-static]`) | `build-release.sh linux` and `linux-aarch64` |
| `build-lld.sh` | Builds LLD, the linker the compiler links every program with, from its sources against the installed LLVM's archives, as one Linux program in `lib/lld/` (`lld-without-manifests.cpp` stands in for the part of LLVM that needs libxml2) | `make cryo` on Linux, `build-release.sh linux`, `ci/install-llvm.sh`, the WSL copy `cryogate selfhost` makes |
| `build-musl.sh` | Builds musl, the C library of a program for `x86_64-unknown-linux-musl`, into `lib/musl/x86_64/`, with LLVM's unwinder and helper functions, from their sources (`musl-patches/` holds the security fixes musl's release page names); the same on Linux and in Git Bash | `build-release.sh`, `make test` (Linux), `ci/install-llvm.sh`, the Windows toolchain action |
| `install-dependencies.sh` | Shipped at the root of every Linux install: builds and runs a hello-world with the installed compiler, and when OpenSSL 3 is missing or the compiler refuses it with E0705 (no C toolchain) offers to install OpenSSL, gcc and the C library headers with the package manager | `install.sh`, the user |
| `install-dependencies.ps1` | Shipped at the root of every Windows install: the same check, with the PATH a new terminal gets, offering llvm-mingw for the current user through winget (`-Yes` installs without asking, `-No` only reports, `-Log` writes the report to a file) | `install.ps1`, the MSI's wizard, the user |

## Toolchain

| script | what it does | called by |
|---|---|---|
| `llvm-version.env` | The one place the LLVM version is pinned, and the OpenSSL a Windows release ships; CI cache keys hash it | CI, release, `ci/install-llvm.sh`, `build-lld.sh`, `build-musl.sh`, `fetch-windows-llvm.sh` |
| `ci/install-llvm.sh` | Installs and caches LLVM, and the LLD and the musl built with it, on the CI runner | CI, release |
| `fetch-arm64-llvm.sh` | Downloads Ubuntu's and apt.llvm.org's ARM64 packages of what an ARM64 compiler is linked against (the C library, LLVM, libclang, OpenSSL) into `.toolchains/linux-aarch64`, checked by apt against its signatures, with an `llvm-config` that answers for them | `make release-linux-aarch64`, release |
| `fetch-windows-llvm.sh` | Downloads the Windows LLVM-C and libclang import libraries and DLLs into `.toolchains/llvm-win`, with LLD, which it places in `lib/lld/` too, and OpenSSL's into `.toolchains/openssl-win` | CI, release, by hand before `make pin` |

## By hand

| script | what it does | called by |
|---|---|---|
| `install-lsp-windows.cmd` | Windows host: packages `tools/CryoAnalyzer` and installs it into VS Code, replacing the installed extension; the server itself is built, installed and checked by `make install-lsp` before it runs | `make install-lsp` (Windows) |
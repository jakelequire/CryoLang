#!/usr/bin/env bash
#
# build-release - build + package one platform's distributable Cryo toolchain.
#
#   scripts/build-release.sh linux     # cryo, cryoc + stdlib   -> dist/cryo-<ver>-linux-x86_64.tar.gz
#   scripts/build-release.sh windows   # cross cryo.exe, cryoc.exe + DLLs -> dist/cryo-<ver>-windows-x86_64.zip
#   scripts/build-release.sh extension # VS Code extension      -> dist/cryo-analyzer-<ver>.vsix
#   scripts/build-release.sh version   # prints <ver>, the version every artifact is named by
#
# Produces the archive AND a sibling `.sha256` under dist/.  The version is
# read from compiler/src/compiler/utils/build_stamp.cryo (the single source
# of truth, which the compiler and the language server report).
#
# Each archive holds three programs side by side in bin/: `cryo`, the tool a
# user runs (tools/CryoTool), `cryoc`, the compiler it runs, and `cryolsp`,
# the language server.  Beside them, lib/lld/ holds LLD, the linker the
# compiler links every program with, and lib/musl/ the C library of a program
# for Linux with musl (scripts/build-musl.sh), the same in both archives.
#
# LINUX: builds the compiler and the language server with `--release-static`:
# they hold libLLVM, libclang and the C++ runtime, so neither has a
# libLLVM-20.so or libclang runtime dependency.  All three programs load the
# C library of the system they run on, a glibc no older than OLDEST_GLIBC, and
# libgcc_s.so.1, which comes with any C compiler: `cryoc interpret` loads the C
# libraries of the program it runs, which only a process with the system's own
# C library can.  The `cryo` tool talks to the package registry over TLS and
# takes OpenSSL from the system too (libssl.so.3, libcrypto.so.3), whose
# updates and certificates are then the ones it uses.  LLD is built from its
# sources (scripts/build-lld.sh) through the same link driver.  No program
# loads anything else (check_system_libraries).
#
# Host prerequisites:
#   linux:   llvm-20-dev + libpolly-20-dev (the static Polly libs llvm-config
#            lists) + libclang-20-dev (the clang archives
#            scripts/build-static-libclang.sh merges), the archives of the
#            system libraries LLVM uses (libzstd-dev, zlib1g-dev,
#            libxml2-dev), libssl-dev for the tool, a C toolchain with static libstdc++ (gcc, g++),
#            curl, make, patch, tar, and dpkg: the notices of the archives the static
#            link takes are their packages' copyright files.
#   windows: x86_64-w64-mingw32-gcc + binutils, the fetched .toolchains (run
#            scripts/fetch-windows-llvm.sh first; llvm-mingw's clang.exe
#            drives the smoke link under wine and its llvm-ar.exe bundles
#            the stdlib archive), wine, zip, and for musl clang-20, llvm-20,
#            make, patch and curl.
#
# WINDOWS is NOT static (no official static windows-gnu libLLVM): the zip
# ships cryoc.exe next to LLVM-C.dll and libclang.dll, and cryo.exe next to
# OpenSSL's two DLLs, all of them and LLD from the fetched .toolchains.
#
# Both ship the stdlib archives of the default profiles (release and --dev),
# built by the shipped compiler under `stdlib/.bin/<triple>/prebuilt/`, and the
# runtime source with the archive of its default configuration (hosted,
# unwind) under `runtime/.bin/<triple>/`.  An archive's key is the compiler's
# bytes, the sources and the options, not where they live, so an installed
# compiler links them as they are; any other it builds on first use.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="${ROOT}/dist"
PLATFORM="${1:-}"
ALLOW_UNSMOKED=0
# --dynamic (linux): link the programs against the host's shared LLVM,
# for a host without the static LLVM libraries.  The tarball then runs only
# where those libraries are installed, so it is named `-dynamic` and no
# release ever ships it; `make install-check` builds one to test the
# installers with.
DYNAMIC=0
# The environment the shipped binaries are linked in: the link driver of the
# Linux build (build_linux), and nothing otherwise.
LINK_ENV=()
shift || true
for arg in "$@"; do
    case "$arg" in
        --allow-unsmoked) ALLOW_UNSMOKED=1 ;;
        --dynamic) DYNAMIC=1 ;;
        *) echo "build-release.sh: unknown argument $arg" >&2; exit 2 ;;
    esac
done

case "$PLATFORM" in
    linux|windows|extension|version) ;;
    *) echo "usage: build-release.sh <linux|windows|extension|version> [--allow-unsmoked] [--dynamic]" >&2; exit 1 ;;
esac

. "${ROOT}/scripts/llvm-version.env"

# The version every artifact is named by, from BuildStamp's VERSION, and
# while PRERELEASE is set, `-<PRERELEASE>.<commits>`, the count of commits
# in HEAD's history - the number `cryo stamp` records and `cryo version`
# prints, which orders the pre-releases as main's history does.  A label
# whose last dot-separated part is a number (`rc.1`) names its pre-release
# itself and gets no count.  A shallow clone counts only what it fetched,
# so it cannot number one.
read_constant() {
    grep -oE "const $1:[[:space:]]*string[[:space:]]*=[[:space:]]*\"[^\"]*\"" \
        "${ROOT}/compiler/src/compiler/utils/build_stamp.cryo" | sed -E 's/.*"([^"]*)".*/\1/'
}
VER="$(read_constant VERSION)"
[ -n "$VER" ] || { echo "error: could not read VERSION from compiler/src/compiler/utils/build_stamp.cryo" >&2; exit 1; }
PRERELEASE="$(read_constant PRERELEASE)"
if [ -n "$PRERELEASE" ]; then
    VER="${VER}-${PRERELEASE}"
    case "${PRERELEASE##*.}" in
        ''|*[!0-9]*)
            [ "$(git -C "$ROOT" rev-parse --is-shallow-repository)" = false ] \
                || { echo "error: a shallow clone cannot number a pre-release; fetch the whole history (git fetch --unshallow)" >&2; exit 1; }
            VER="${VER}.$(git -C "$ROOT" rev-list --count HEAD)" ;;
    esac
fi

if [ "$PLATFORM" = version ]; then echo "$VER"; exit 0; fi
echo "[build-release] cryo v${VER} -> ${PLATFORM}"
mkdir -p "$DIST"

stage_common() {
    # $1 = staging dir.  Copies the stdlib source, LICENSE, VERSION.
    local stage="$1"
    mkdir -p "${stage}/stdlib"
    ( cd "${ROOT}/stdlib" && tar --exclude='.bin' -cf - . ) | ( cd "${stage}/stdlib" && tar -xf - )
    [ -f "${ROOT}/LICENSE" ] && cp "${ROOT}/LICENSE" "${stage}/LICENSE" || true
    stage_third_party_licenses "$stage"
    # Built anew from its sources, whatever this checkout's lib/musl holds.
    "${ROOT}/scripts/build-musl.sh" --output="${stage}/lib/musl/x86_64"
    echo "$VER" > "${stage}/VERSION"
}

stage_runtime() {
    # $1 = staging dir.  Copies the runtime source, beside the stdlib's.
    #
    # HARD requirement, not an extra: codegen emits a call to the external
    # `__cryo_panic` for every panic, and the definition comes from the
    # runtime archive on the link line, which the compiler builds from these
    # sources on first use (the `<bindir>/../runtime` it looks in).  A
    # distribution without them produces a compiler that cannot link ANY
    # program.  The smoke builds the archive of the default configuration,
    # and it ships beside the sources (smoke_stage).
    local stage="$1"
    [ -f "${ROOT}/runtime/lib.cryo" ] || { echo "error: no runtime source at ${ROOT}/runtime" >&2; exit 1; }
    mkdir -p "${stage}/runtime"
    ( cd "${ROOT}/runtime" && tar --exclude='.bin' -cf - . ) | ( cd "${stage}/runtime" && tar -xf - )
}

smoke_stage() {
    # $1 = staging dir, $2 = exe name, $3 = 1 when the artifact is foreign here,
    # $4 = the link driver a foreign compiler runs, when it needs one, and
    # $5 = the archiver it bundles the stdlib archive with.
    #
    # Nothing executed a release artifact before it was published: the tag
    # workflow builds the archive, uploads it and attaches it, and the verify
    # job beside it exercises a DIFFERENT binary built by a different link.
    # The one place an artifact is run at all asks it for `--version`, which is
    # whether it starts and not whether it works.
    #
    # This compiles a hello-world with the staged tree and runs it, before the
    # archive is packaged, so a tree that cannot compile is never wrapped up.
    local stage="$1" exe="$2" foreign="$3" driver="${4:-}" archiver="${5:-}"
    local runner=() smoke_env=()
    if [ "$foreign" = 1 ]; then
        if command -v wine >/dev/null 2>&1; then
            runner=(wine)
            # The staged cryoc.exe builds as a Windows host, whose link driver
            # is `cc` and archiver `ar`, and wine has neither.  Windows
            # programs have to do both: the compiler launches them through
            # `cmd /c`, so their paths are spelled as wine's Z: drive sees the
            # host filesystem.
            if [ -n "$driver" ]; then
                [ -f "$driver" ] || { echo "error: link driver ${driver} missing - run scripts/fetch-windows-llvm.sh first" >&2; exit 1; }
                smoke_env+=("CRYO_CC=Z:$(printf '%s' "$driver" | tr '/' '\\')")
            fi
            if [ -n "$archiver" ]; then
                [ -f "$archiver" ] || { echo "error: archiver ${archiver} missing - run scripts/fetch-windows-llvm.sh first" >&2; exit 1; }
                smoke_env+=("CRYO_AR=Z:$(printf '%s' "$archiver" | tr '/' '\\')")
            fi
        elif [ "$ALLOW_UNSMOKED" = 1 ]; then
            echo "[build-release] NOT SMOKED: ${exe} cannot run on this host and"                  "no wine is installed (--allow-unsmoked).  The archive is being"                  "packaged without ever having compiled anything." >&2
            return 0
        else
            echo "error: cannot run ${exe} here to smoke the archive (no wine)." >&2
            echo "  Install wine, build on the target OS, or pass --allow-unsmoked" >&2
            echo "  and accept that the archive ships unexercised." >&2
            exit 1
        fi
    fi
    # The staged tool and the compiler beside it each report the version the
    # archive is named by.
    local reported program
    for program in cryo cryoc; do
        reported="$(env "${smoke_env[@]}" "${runner[@]}" "${stage}/bin/${exe/cryo/$program}" --version | tr -d '\r')"
        case "$reported" in
            "${program} version ${VER}+"*) ;;
            *) echo "error: the staged ${program} reports '${reported}', not version ${VER}" >&2; exit 1 ;;
        esac
    done
    # The first smoke builds the stdlib archives of the default profiles, and
    # the runtime archive of the default configuration, with the staged
    # compiler; they ship, and the trees are then marked shipped, so an
    # installed compiler only reads them and builds any other archive in the
    # user's cache.  The second runs from a copy of the tree in another
    # directory, as an install is, with an empty cache: an archive it built
    # there, or a file it changed in the tree, is one every installed
    # compiler would build again.
    rm -rf "${stage}/stdlib/.bin" "${stage}/runtime/.bin"
    make -C "$ROOT" cryogate >/dev/null
    # Named with the host's suffix: a checkout shared with another OS holds
    # that OS's cryogate beside this one's.
    local cryogate="${ROOT}/tools/CryoGate/build/cryogate"
    if host_is windows; then cryogate="${cryogate}.exe"; fi
    env "${smoke_env[@]}" "$cryogate" release-smoke "$stage" "$exe" "${runner[@]}"
    trim_stdlib_archives "$stage"
    trim_runtime_archives "$stage"
    touch "${stage}/stdlib/.bin/shipped" "${stage}/runtime/.bin/shipped"
    local moved="${stage}.moved" home="${stage}.home" home_spec shipped
    rm -rf "$moved" "$home"
    cp -R "$stage" "$moved"
    mkdir -p "$home"
    home_spec="$home"
    if [ "${runner[*]:-}" = wine ]; then home_spec="Z:$(printf '%s' "$home" | tr '/' '\\')"; fi
    shipped="$(cd "$stage" && find stdlib/.bin runtime/.bin -type f | sort | xargs sha256sum)"
    env "${smoke_env[@]}" "CRYO_HOME=${home_spec}" "$cryogate" release-smoke "$moved" "$exe" "${runner[@]}"
    [ "$shipped" = "$(cd "$moved" && find stdlib/.bin runtime/.bin -type f | sort | xargs sha256sum)" ] \
        || { echo "error: a copy of the staged tree elsewhere changed its shipped stdlib or runtime archives" >&2; exit 1; }
    local built
    built="$(find "$home" -name '*.manifest')"
    [ -z "$built" ] \
        || { echo "error: a copy of the staged tree elsewhere built archives it does not ship:" >&2; echo "$built" >&2; exit 1; }
    rm -rf "$moved" "$home"
}

trim_runtime_archives() {
    # $1 = staging dir.  Keeps what a program's link reads from each runtime
    # archive directory: the archive and its manifest.
    local stage="$1" home
    for home in "${stage}"/runtime/.bin/*/*/*/; do
        [ -f "${home}runtime.manifest" ] || { echo "error: ${home} holds no runtime manifest" >&2; exit 1; }
        find "$home" -type f ! -name libcryort.a ! -name runtime.manifest -delete
        find "$home" -type d -empty -delete
    done
}

trim_stdlib_archives() {
    # $1 = staging dir.  Keeps what a program's link reads from each archive
    # directory: the archive, its manifest, and the objects of the modules
    # with startup code, which the link names on its own.  The stdlib build's
    # other objects, its IR and its incremental records are left behind.
    local stage="$1" home keep file
    for home in "${stage}"/stdlib/.bin/*/prebuilt/*/; do
        [ -f "${home}stdlib.manifest" ] || { echo "error: ${home} holds no stdlib manifest" >&2; exit 1; }
        keep="$(awk '$1 == "module" && $3 == "1" { print $5 }' "${home}stdlib.manifest")"
        while IFS= read -r file; do
            case "${file#"$home"}" in
                libcryo.a|stdlib.manifest) ;;
                *) printf '%s\n' "$keep" | grep -qxF "${file#"$home"}" || rm -f "$file" ;;
            esac
        done < <(find "$home" -type f)
        find "$home" -type d -empty -delete
    done
    # What the smoke's link driver answered about itself describes the
    # build machine's toolchain, not the user's.
    rm -rf "${stage}"/stdlib/.bin/*/toolchain
}

stamp_binary() {
    # $1 = a staged program.  Stamped with the checkout it was built from,
    # for `cryo version` and the server's `serverInfo.version`, by the compiler this tree built: its stamp
    # holds every field the shipped compiler reads, where the pin, an older
    # compiler, writes only those it knows.  Stamped after stripping: the
    # stamp records the size and digest of the bytes that ship, which the
    # compiler then reads instead of hashing itself.
    local stamper="${ROOT}/compiler/build/cryoc"
    if host_is windows; then stamper="${stamper}.exe"; fi
    ( cd "$ROOT" && "$stamper" stamp "$1" --profile=release )
}

stage_clang_headers() {
    # $1 = staging dir, $2 = the clang resource directory to ship from.
    # libclang reads its builtin headers (stddef.h, stdint.h, ...) from its
    # resource directory, and a shipped compiler names <tree>/lib/clang/<major>
    # as that, since no user's machine need have clang's own; without them
    # a C import takes every `size_t` for an `int`.
    local stage="$1" source="$2"
    [ -f "${source}/include/stddef.h" ] \
        || { echo "error: no clang builtin headers at ${source}/include" >&2; exit 1; }
    mkdir -p "${stage}/lib/clang/${LLVM_MAJOR}"
    cp -R "${source}/include" "${stage}/lib/clang/${LLVM_MAJOR}/include"
}

stage_program() {
    # $1 = staging dir, $2 = the compiler that builds it, $3 = the project's
    # directory, $4 = the binary's name, then the build's own options.  The
    # `cryo` tool and the language server ship beside the compiler, built by
    # the compiler that ships, from the same tree, through the same link
    # driver (LINK_ENV).
    local stage="$1" compiler="$2" project="$3" name="$4"
    shift 4
    echo "[build-release] building ${name}"
    rm -rf "${ROOT}/${project}/build/release"
    ( cd "${ROOT}/${project}" && env "${LINK_ENV[@]}" CRYO_STDLIB="${ROOT}/stdlib" \
        "$compiler" build --release --no-incremental --build-dir=build/release "$@" )
    [ -f "${ROOT}/${project}/build/release/${name}" ] \
        || { echo "error: ${name} not produced at ${project}/build/release" >&2; exit 1; }
    cp "${ROOT}/${project}/build/release/${name}" "${stage}/bin/${name}"
}

pack_zip() {
    # $1 = archive, $2 = directory below $DIST.  `zip` where it is installed;
    # a Windows host packs with the tar that ships with Windows, which
    # writes a zip for a .zip name.
    if command -v zip >/dev/null 2>&1; then
        ( cd "$DIST" && zip -qr "$1" "$2" )
    else
        ( cd "$DIST" && "${SYSTEMROOT:-C:/Windows}/System32/tar.exe" -a -c -f "$(basename "$1")" "$2" )
    fi
}

host_is() {   # $1 = linux|windows
    case "$(uname -s 2>/dev/null || echo unknown)" in
        Linux)                     [ "$1" = linux ] ;;
        MINGW*|MSYS*|CYGWIN*)      [ "$1" = windows ] ;;
        *)                         false ;;
    esac
}

stage_third_party_licenses() {
    # libLLVM is redistributed (statically linked into the Linux cryoc, shipped
    # as LLVM-C.dll on Windows), and so is LLD, under the same license. That
    # Apache-2.0-with-LLVM-exceptions license MUST accompany the binaries, so this is a hard requirement, not best-effort.
    local stage="$1"
    local llvm_lic="${ROOT}/LLVM-LICENSE.txt"
    [ -f "$llvm_lic" ] || { echo "error: ${llvm_lic} missing - libLLVM is redistributed and its license must ship" >&2; exit 1; }
    mkdir -p "${stage}/THIRD_PARTY_LICENSES"
    cp "$llvm_lic" "${stage}/THIRD_PARTY_LICENSES/LLVM-LICENSE.txt"
    # The `cryo` tool holds zstd, which unpacks the registry's archives.
    cp "${ROOT}/tools/CryoTool/ZSTD-LICENSE.txt" "${stage}/THIRD_PARTY_LICENSES/ZSTD-LICENSE.txt"
    # The standard library's tables of letters are written from the Unicode
    # Character Database, whose license asks to go with copies of its data.
    cp "${ROOT}/UNICODE-LICENSE.txt" "${stage}/THIRD_PARTY_LICENSES/UNICODE-LICENSE.txt"
    # musl, whose license asks to go with every copy; the unwinder and the
    # helper functions beside it are LLVM's.
    cp "${ROOT}/MUSL-LICENSE.txt" "${stage}/THIRD_PARTY_LICENSES/MUSL-LICENSE.txt"
}

# The oldest glibc the shipped Linux programs run on: the one the oldest
# systems with OpenSSL 3 have (Ubuntu 22.04, Debian 12 and RHEL 9 have it or
# newer).
OLDEST_GLIBC=2.34

system_link_driver() {
    # $1 = a directory to write to.  Prints the C driver the shipped programs
    # are linked through.  A program linked dynamically asks for the newest
    # version of each glibc function the build machine has, so one built here
    # would not start on an older system: glibc gave some of libm's functions
    # a new version after OLDEST_GLIBC.  The link reads a stand-in for libm
    # instead, with the same functions, each only at its first version, which
    # every later glibc still has; the linker takes the two for one library,
    # so the real one is not read.  The stand-in never ships.
    # glibc's libmvec, which the link reads beside libm, asks for the newer
    # versions too, and finds them in the real libm when a program starts: the
    # linker is told not to refuse a shared library for what it lacks here.
    local directory="$1" driver="${CRYO_CC:-cc}"
    mkdir -p "$directory"
    # Each function's first version, as `<version> <name>`.
    readelf -W --dyn-syms "$($driver -print-file-name=libm.so.6)" \
        | awk '($4 == "FUNC" || $4 == "IFUNC") && $7 != "UND" { sub(/@@?/, " ", $8); print $8 }' \
        | awk 'NF == 2 { print $2, $1 }' | sort -k2,2 -k1,1V | awk '!seen[$2]++' | sort -k1,1V > "${directory}/functions"
    grep -q ' fmod$' "${directory}/functions" || { echo "error: cannot read the functions of this host's libm" >&2; exit 1; }
    awk '{ print "void " $2 "(void) { }" }' "${directory}/functions" > "${directory}/libm.c"
    awk '$1 != version { if (version) print "};"; version = $1; print version " { global:" }
         { print "    " $2 ";" }
         END { print "};" }' "${directory}/functions" > "${directory}/libm.map"
    $driver -w -shared -fPIC -fno-builtin -nostdlib -Wl,-soname,libm.so.6 \
        -Wl,--version-script="${directory}/libm.map" -o "${directory}/libm.so.6" "${directory}/libm.c"
    echo "${driver} -Wl,--push-state,--no-as-needed ${directory}/libm.so.6 -Wl,--pop-state -Wl,--allow-shlib-undefined"
}

llvm_link_driver() {
    # $1 = a directory to write to, $2 = the driver system_link_driver
    # printed.  Prints the driver of the programs that hold LLVM, whose
    # archives call functions younger than OLDEST_GLIBC: the link takes those
    # from scripts/newer-glibc.c.
    local directory="$1" driver="$2"
    ${CRYO_CC:-cc} -std=c11 -O2 -Wall -Werror -fPIC -c -o "${directory}/newer-glibc.o" "${ROOT}/scripts/newer-glibc.c"
    echo "${driver} ${directory}/newer-glibc.o"
}

check_system_libraries() {
    # $1 = a staged program, then the libraries it may load besides the C
    # library and libgcc, each of which it must.  What a program loads, and
    # the glibc it asks for, are what a user's system must have before any
    # command runs, so a new library or a newer glibc is refused here.
    local program="$1" name needed library newest
    shift
    name="$(basename "$program")"
    newest="$(readelf -V "$program" | grep -oE 'GLIBC_[0-9]+(\.[0-9]+)+' | sed 's/GLIBC_//' | sort -uV | tail -1)"
    [ -n "$newest" ] || { echo "error: the shipped ${name} does not load the system's C library" >&2; exit 1; }
    if [ "$(printf '%s\n' "$newest" "$OLDEST_GLIBC" | sort -V | tail -1)" != "$OLDEST_GLIBC" ]; then
        echo "error: the shipped ${name} needs glibc ${newest}, newer than ${OLDEST_GLIBC}; what asks for it (see system_link_driver):" >&2
        readelf -W --dyn-syms "$program" | grep -F "@GLIBC_${newest}" >&2
        exit 1
    fi
    needed="$(readelf -d "$program" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p')"
    for library in $needed; do
        case " libgcc_s.so.1 libc.so.6 libm.so.6 ld-linux-x86-64.so.2 $* " in
            *" ${library} "*) ;;
            *) echo "error: the shipped ${name} loads ${library}, which no install promises" >&2; exit 1 ;;
        esac
    done
    for library in "$@"; do
        printf '%s\n' "$needed" | grep -qxF "$library" \
            || { echo "error: the shipped ${name} does not load the system's ${library}" >&2; exit 1; }
    done
}

stage_static_library_notices() {
    # $1 = staging dir.  The Linux cryoc, cryolsp and LLD carry, besides LLVM,
    # the C++ runtime and the system libraries LLVM uses
    # (`llvm-config --system-libs --link-static`), each from an archive
    # the build host's package manager installed.  The copyright file of
    # each archive's package ships beside LLVM's licence, so the notices
    # are those of the very archives linked.
    local stage="$1" archive path package
    command -v dpkg >/dev/null 2>&1 \
        || { echo "error: dpkg is needed to find the packages of the archives the static link takes" >&2; exit 1; }
    for archive in libstdc++.a libgcc.a libz.a libzstd.a libxml2.a; do
        path="$("${CRYO_CC:-gcc}" -print-file-name="$archive")"
        [ -f "$path" ] || { echo "error: the static link's ${archive} is not installed" >&2; exit 1; }
        package="$(dpkg -S "$(readlink -f "$path")" | head -1 | cut -d: -f1)"
        [ -f "/usr/share/doc/${package}/copyright" ] \
            || { echo "error: ${package}, which installed ${archive}, has no /usr/share/doc/${package}/copyright" >&2; exit 1; }
        cp -L "/usr/share/doc/${package}/copyright" "${stage}/THIRD_PARTY_LICENSES/${package}.txt"
    done
}

build_linux() {
    local stage="${DIST}/cryo-${VER}-linux-x86_64"
    rm -rf "$stage"; mkdir -p "${stage}/bin"

    # The tool too: building it fetches the packages the shipped one is built from.
    echo "[build-release] building the bootstrap compiler and tool"
    make -C "$ROOT" cryo >/dev/null

    local link=(--release-static) name="cryo-${VER}-linux-x86_64"
    local tool_driver
    tool_driver="$(system_link_driver "${DIST}/link")"
    if [ "$DYNAMIC" = 1 ]; then
        link=(--profile=release); name="${name}-dynamic"
    else
        # The static libclang `[link.release-static]` names.
        "${ROOT}/scripts/build-static-libclang.sh"
        LINK_ENV=("CRYO_CC=$(llvm_link_driver "${DIST}/link" "$tool_driver")")
    fi
    mkdir -p "${stage}/lib/lld"
    if [ "$DYNAMIC" = 1 ]; then
        cp "${ROOT}/lib/lld/ld.lld" "${stage}/lib/lld/ld.lld"
    else
        env "${LINK_ENV[@]}" "${ROOT}/scripts/build-lld.sh" --output="${stage}/lib/lld/ld.lld"
        check_system_libraries "${stage}/lib/lld/ld.lld"
    fi
    echo "[build-release] linking cryoc (${link[*]})"
    rm -rf "${ROOT}/compiler/build/release-static"
    ( cd "${ROOT}/compiler" && env "${LINK_ENV[@]}" CRYO_STDLIB="${ROOT}/stdlib" \
        ./build/cryoc build "${link[@]}" --no-incremental \
        --build-dir=build/release-static )

    local out="${ROOT}/compiler/build/release-static/cryoc"
    [ -x "$out" ] || { echo "error: cryoc not produced at $out" >&2; exit 1; }
    cp "$out" "${stage}/bin/cryoc"

    stage_program "$stage" "${ROOT}/compiler/build/cryoc" tools/CryoLSP cryolsp "${link[@]}"
    # The tool holds no LLVM, and loads OpenSSL.
    LINK_ENV=("CRYO_CC=${tool_driver}")
    stage_program "$stage" "${ROOT}/compiler/build/cryoc" tools/CryoTool cryo --profile=release
    rm -rf "${DIST}/link"
    local binary
    for binary in cryo cryoc cryolsp; do
        strip "${stage}/bin/${binary}" 2>/dev/null || true
        stamp_binary "${stage}/bin/${binary}"
    done

    check_system_libraries "${stage}/bin/cryo" libssl.so.3 libcrypto.so.3
    if [ "$DYNAMIC" = 0 ]; then
        check_system_libraries "${stage}/bin/cryoc"
        check_system_libraries "${stage}/bin/cryolsp"
    fi

    stage_common "$stage"
    if [ "$DYNAMIC" = 0 ]; then stage_static_library_notices "$stage"; fi
    stage_runtime "$stage"
    stage_clang_headers "$stage" "$("${CRYO_LLVM_CONFIG:-llvm-config-${LLVM_MAJOR}}" --libdir)/clang/${LLVM_MAJOR}"
    cp "${ROOT}/scripts/install-dependencies.sh" "${stage}/install-dependencies.sh"
    chmod +x "${stage}/install-dependencies.sh"

    if host_is linux; then smoke_stage "$stage" "cryo" 0; else smoke_stage "$stage" "cryo" 1; fi

    local archive="${DIST}/${name}.tar.gz"
    ( cd "$DIST" && tar -czf "$archive" "cryo-${VER}-linux-x86_64" )
    ( cd "$DIST" && sha256sum "$(basename "$archive")" > "$(basename "$archive").sha256" )
    rm -rf "$stage"
    echo "[build-release] wrote ${archive#$ROOT/}"
}

build_windows() {
    local stage="${DIST}/cryo-${VER}-windows-x86_64"
    rm -rf "$stage"; mkdir -p "${stage}/bin"

    local dll="${ROOT}/.toolchains/llvm-win/bin/LLVM-C.dll"
    local clang_dll="${ROOT}/.toolchains/llvm-win/bin/libclang.dll"
    [ -f "$dll" ] || { echo "error: ${dll} missing - run scripts/fetch-windows-llvm.sh first" >&2; exit 1; }
    [ -f "$clang_dll" ] || { echo "error: ${clang_dll} missing - run scripts/fetch-windows-llvm.sh first" >&2; exit 1; }
    local lld="${ROOT}/.toolchains/llvm-win/bin/ld.lld.exe"
    [ -f "$lld" ] || { echo "error: ${lld} missing - run scripts/fetch-windows-llvm.sh first" >&2; exit 1; }
    local openssl="${ROOT}/.toolchains/openssl-win"
    [ -f "${openssl}/bin/libssl-4-x64.dll" ] || { echo "error: ${openssl}/bin/libssl-4-x64.dll missing - run scripts/fetch-windows-llvm.sh first" >&2; exit 1; }

    # A Windows host builds the programs natively; any other cross-builds
    # them with the host compiler.
    local exe="${ROOT}/compiler/build/cryoc.exe"
    if host_is windows; then
        echo "[build-release] building cryoc.exe and cryo.exe"
        make -C "$ROOT" cryo >/dev/null
        [ -f "$exe" ] || { echo "error: cryoc.exe not produced at $exe" >&2; exit 1; }
        stage_program "$stage" "$exe" tools/CryoTool cryo.exe
        stage_program "$stage" "$exe" tools/CryoLSP cryolsp.exe
    else
        echo "[build-release] cross-building cryoc.exe"
        make -C "$ROOT" cryo-exe >/dev/null
        [ -f "$exe" ] || { echo "error: cryoc.exe not produced at $exe" >&2; exit 1; }
        local project
        for project in tools/CryoTool:cryo.exe tools/CryoLSP:cryolsp.exe; do
            CRYO_CC="clang-20 --target=x86_64-w64-mingw32" \
                stage_program "$stage" "${ROOT}/compiler/build/cryoc" "${project%%:*}" "${project##*:}" \
                --target=x86_64-pc-windows-gnu
        done
    fi
    cp "$exe" "${stage}/bin/cryoc.exe"
    local binary
    for binary in cryo cryoc cryolsp; do stamp_binary "${stage}/bin/${binary}.exe"; done
    cp "$dll" "${stage}/bin/LLVM-C.dll"
    # libclang.dll: runtime dep of the C-import engine (Compiler::Bindgen).
    cp "$clang_dll" "${stage}/bin/libclang.dll"
    mkdir -p "${stage}/lib/lld"
    cp "$lld" "${stage}/lib/lld/ld.lld.exe"
    # OpenSSL's: runtime deps of the tool, which talks to the registry over TLS.
    cp "${openssl}/bin/libssl-4-x64.dll" "${openssl}/bin/libcrypto-4-x64.dll" "${stage}/bin/"

    stage_common "$stage"
    cp "${openssl}/LICENSE" "${stage}/THIRD_PARTY_LICENSES/OPENSSL-LICENSE.txt"
    stage_runtime "$stage"
    stage_clang_headers "$stage" "${ROOT}/.toolchains/llvm-win/lib/clang/${LLVM_MAJOR}"
    cp "${ROOT}/scripts/install-dependencies.ps1" "${stage}/install-dependencies.ps1"
    cp "${ROOT}/scripts/user-setup.ps1" "${stage}/user-setup.ps1"

    if host_is windows; then
        smoke_stage "$stage" "cryo.exe" 0
    else
        smoke_stage "$stage" "cryo.exe" 1 "${ROOT}/.toolchains/llvm-mingw/bin/clang.exe" \
            "${ROOT}/.toolchains/llvm-mingw/bin/llvm-ar.exe"
    fi

    local archive="${DIST}/cryo-${VER}-windows-x86_64.zip"
    rm -f "$archive"
    pack_zip "$archive" "cryo-${VER}-windows-x86_64"
    ( cd "$DIST" && sha256sum "$(basename "$archive")" > "$(basename "$archive").sha256" )
    rm -rf "$stage"
    echo "[build-release] wrote ${archive#$ROOT/}"
}

build_extension() {
    # The VS Code extension, packaged at this release's version (its
    # package.json keeps the bare release number).  The bundle is built from
    # the packages package-lock.json pins: `npm ci` installs them where
    # node_modules is missing.  vsce runs the bundle's production build
    # (`vscode:prepublish`) and packs only what .vscodeignore leaves.
    local source="${ROOT}/tools/CryoAnalyzer"
    command -v npm >/dev/null 2>&1 \
        || { echo "error: npm is needed to package the extension" >&2; exit 1; }
    if [ ! -d "${source}/node_modules" ]; then ( cd "$source" && npm ci ); fi
    local archive="${DIST}/cryo-analyzer-${VER}.vsix"
    rm -f "$archive"
    ( cd "$source" && npx vsce package "$VER" --no-update-package-json --no-git-tag-version \
        --no-dependencies --out "$archive" )
    [ -f "$archive" ] || { echo "error: ${archive} not produced" >&2; exit 1; }
    ( cd "$DIST" && sha256sum "$(basename "$archive")" > "$(basename "$archive").sha256" )
    echo "[build-release] wrote ${archive#$ROOT/}"
}

case "$PLATFORM" in
    linux)     build_linux ;;
    windows)   build_windows ;;
    extension) build_extension ;;
esac

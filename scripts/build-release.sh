#!/usr/bin/env bash
#
# build-release - build + package one platform's distributable Cryo toolchain.
#
#   scripts/build-release.sh linux     # static cryo, cryoc + stdlib -> dist/cryo-<ver>-linux-x86_64.tar.gz
#                                      # and its glibc relink kit -> dist/cryo-<ver>-linux-x86_64-relink.tar.gz
#   scripts/build-release.sh windows   # cross cryo.exe, cryoc.exe + DLL -> dist/cryo-<ver>-windows-x86_64.zip
#   scripts/build-release.sh extension # VS Code extension      -> dist/cryo-analyzer-<ver>.vsix
#   scripts/build-release.sh version   # prints <ver>, the version every artifact is named by
#
# Produces the archive AND a sibling `.sha256` under dist/.  The version is
# read from compiler/src/compiler/utils/build_stamp.cryo (the single source
# of truth, which the compiler and the language server report).
#
# Each archive holds three programs side by side in bin/: `cryo`, the tool a
# user runs (tools/CryoTool), `cryoc`, the compiler it runs, and `cryolsp`,
# the language server.
#
# LINUX: builds the shipped programs with `--release-static`, i.e. statically
# linked; the compiler and the server hold libLLVM, libclang and the C++
# runtime, so no binary has a libLLVM-20.so or libclang runtime dependency.  Honors the static-link env knobs, which is how the same
# script produces a fully-static MUSL binary when run inside an Alpine
# container (set before invoking):
#     CRYO_LLVM_CONFIG=llvm-config   # Alpine's musl-built llvm-config
#     CRYO_CC=clang                  # Alpine's musl clang as the link driver
# On a glibc host with neither set it produces a fully-static glibc binary.
#
# Host prerequisites:
#   linux:   llvm-20-dev + libpolly-20-dev (the static Polly libs llvm-config
#            lists) + libclang-20-dev (the clang archives
#            scripts/build-static-libclang.sh merges), the archives of the
#            system libraries LLVM uses (libzstd-dev, zlib1g-dev,
#            libxml2-dev), a C toolchain with static libstdc++ (gcc, g++),
#            curl, make, tar, and dpkg: the notices of the archives the static
#            link takes are their packages' copyright files.
#            (Alpine/musl: llvm20-static llvm20-dev clang lld musl-dev
#             libstdc++-dev + the static C++ runtime; gcompat to run the pin;
#             and the notices read from apk's database instead of dpkg's.)
#   windows: x86_64-w64-mingw32-gcc + binutils, the fetched .toolchains (run
#            scripts/fetch-windows-llvm.sh first; llvm-mingw's clang.exe
#            drives the smoke link under wine and its llvm-ar.exe bundles
#            the stdlib archive), wine, zip.
#
# WINDOWS is NOT static (no official static windows-gnu libLLVM): the zip
# ships cryoc.exe next to LLVM-C.dll (its runtime dep).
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
# The environment the shipped binaries are linked in: the relink capture's,
# for the static Linux build (build_linux), and nothing otherwise.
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
    # as LLVM-C.dll on Windows). Its Apache-2.0-with-LLVM-exceptions license
    # MUST accompany the binary, so this is a hard requirement, not best-effort.
    local stage="$1"
    local llvm_lic="${ROOT}/LLVM-LICENSE.txt"
    [ -f "$llvm_lic" ] || { echo "error: ${llvm_lic} missing - libLLVM is redistributed and its license must ship" >&2; exit 1; }
    mkdir -p "${stage}/THIRD_PARTY_LICENSES"
    cp "$llvm_lic" "${stage}/THIRD_PARTY_LICENSES/LLVM-LICENSE.txt"
}

stage_static_library_notices() {
    # $1 = staging dir.  The static Linux cryoc and cryolsp carry, besides
    # LLVM, the C library, the C++ runtime and the system libraries LLVM
    # uses (`llvm-config --system-libs --link-static`), each from an archive
    # the build host's package manager installed.  The copyright file of
    # each archive's package ships beside LLVM's licence, so the notices
    # are those of the very archives linked.
    local stage="$1" archive path package
    command -v dpkg >/dev/null 2>&1 \
        || { echo "error: dpkg is needed to find the packages of the archives the static link takes" >&2; exit 1; }
    for archive in libc.a libstdc++.a libgcc.a libgcc_eh.a libz.a libzstd.a libxml2.a; do
        path="$("${CRYO_CC:-gcc}" -print-file-name="$archive")"
        [ -f "$path" ] || { echo "error: the static link's ${archive} is not installed" >&2; exit 1; }
        package="$(dpkg -S "$(readlink -f "$path")" | head -1 | cut -d: -f1)"
        [ -f "/usr/share/doc/${package}/copyright" ] \
            || { echo "error: ${package}, which installed ${archive}, has no /usr/share/doc/${package}/copyright" >&2; exit 1; }
        cp -L "/usr/share/doc/${package}/copyright" "${stage}/THIRD_PARTY_LICENSES/${package}.txt"
    done
    cat > "${stage}/THIRD_PARTY_LICENSES/RELINKING.txt" <<EOF
bin/cryo, bin/cryoc and bin/cryolsp are linked statically against the GNU C Library
(glibc), which is licensed under the GNU Lesser General Public License,
version 2.1 (libc6-dev.txt).  To let you link them against a different or
modified glibc, every Linux release also publishes
cryo-${VER}-linux-x86_64-relink.tar.gz: the programs linked with everything
but the C library, as relocatable objects, and the script holding the link
line that finishes them.  Its README says how to use it.
EOF
}

stage_relink_kit() {
    # $1 = staging dir, $2 = the capture relink-capture.sh wrote while the
    # static programs were linked.  glibc is LGPL-2.1, and each of them
    # holds it: whoever receives them may link them against another
    # glibc.  The kit ships beside the tarball with what that takes - each
    # program's link without the C library (`<name>.o`, debug information
    # stripped), and `relink.sh`, the link line that finishes it - and is
    # proven here: the programs it links must pass the release smoke.
    local stage="$1" capture="$2" name libraries
    local kit="${DIST}/cryo-${VER}-linux-x86_64-relink"
    rm -rf "$kit"; mkdir -p "$kit"
    {
        echo '#!/bin/sh'
        echo '# Link cryo, cryoc and cryolsp from the objects beside this script, into the'
        echo '# directory named (default: the current one).  CC names the C driver'
        echo '# (default: cc); LDFLAGS reaches it ahead of the objects, to point it at'
        echo '# another glibc.  See README.'
        echo 'set -eu'
        echo 'here="$(cd "$(dirname "$0")" && pwd)"'
        echo 'out="${1:-.}"'
        echo 'mkdir -p "$out"'
    } > "${kit}/relink.sh"
    for name in cryo cryoc cryolsp; do
        [ -f "${capture}/${name}.o" ] && [ -f "${capture}/${name}.libs" ] \
            || { echo "error: the link of ${name} was not captured in ${capture}" >&2; exit 1; }
        cp "${capture}/${name}.o" "${kit}/${name}.o"
        strip --strip-debug "${kit}/${name}.o"
        libraries="$(cat "${capture}/${name}.libs")"
        echo "\"\${CC:-cc}\" \${LDFLAGS:-} -static -o \"\$out/${name}\" \"\$here/${name}.o\" ${libraries}" >> "${kit}/relink.sh"
    done
    chmod +x "${kit}/relink.sh"
    cp "${ROOT}/scripts/relink-README.md" "${kit}/README.md"
    sed -i "s/@VERSION@/${VER}/g" "${kit}/README.md"
    cp "${stage}/LICENSE" "${kit}/LICENSE"
    cp -R "${stage}/THIRD_PARTY_LICENSES" "${kit}/THIRD_PARTY_LICENSES"

    echo "[build-release] checking that the relink kit links a working cryo"
    local relinked="${stage}.relinked" home="${stage}.relinked-home"
    rm -rf "$relinked" "$home"
    cp -R "$stage" "$relinked"
    mkdir -p "$home"
    "${kit}/relink.sh" "${relinked}/bin"
    CRYO_HOME="$home" "${ROOT}/tools/CryoGate/build/cryogate" release-smoke "$relinked" cryo
    rm -rf "$relinked" "$home"

    local archive="${kit}.tar.gz"
    ( cd "$DIST" && tar -czf "$archive" "$(basename "$kit")" )
    ( cd "$DIST" && sha256sum "$(basename "$archive")" > "$(basename "$archive").sha256" )
    rm -rf "$kit"
    echo "[build-release] wrote ${archive#$ROOT/}"
}

build_linux() {
    local stage="${DIST}/cryo-${VER}-linux-x86_64"
    rm -rf "$stage"; mkdir -p "${stage}/bin"

    echo "[build-release] building the bootstrap compiler"
    make -C "$ROOT" cryoc >/dev/null

    local link=(--release-static) name="cryo-${VER}-linux-x86_64"
    local capture="${DIST}/relink-capture"
    if [ "$DYNAMIC" = 1 ]; then
        link=(--profile=release); name="${name}-dynamic"
    else
        # The static libclang `[link.release-static]` names.
        "${ROOT}/scripts/build-static-libclang.sh"
        rm -rf "$capture"
        LINK_ENV=("CRYO_CC=${ROOT}/scripts/relink-capture.sh"
                  "CRYO_RELINK_DRIVER=${CRYO_CC:-cc}"
                  "CRYO_RELINK_KIT=${capture}")
    fi
    echo "[build-release] linking cryoc (${link[*]})"
    rm -rf "${ROOT}/compiler/build/release-static"
    ( cd "${ROOT}/compiler" && env "${LINK_ENV[@]}" CRYO_STDLIB="${ROOT}/stdlib" \
        ./build/cryoc build "${link[@]}" --no-incremental \
        --build-dir=build/release-static )

    local out="${ROOT}/compiler/build/release-static/cryoc"
    [ -x "$out" ] || { echo "error: static cryoc not produced at $out" >&2; exit 1; }
    cp "$out" "${stage}/bin/cryoc"

    stage_program "$stage" "${ROOT}/compiler/build/cryoc" tools/CryoTool cryo "${link[@]}"
    stage_program "$stage" "${ROOT}/compiler/build/cryoc" tools/CryoLSP cryolsp "${link[@]}"
    local binary
    for binary in cryo cryoc cryolsp; do
        strip "${stage}/bin/${binary}" 2>/dev/null || true
        stamp_binary "${stage}/bin/${binary}"
    done

    # Confirm each really is fully static: no libLLVM runtime dep, and no
    # dynamic loader at all (glibc ldd: "not a dynamic executable";
    # musl ldd: "not a valid dynamic program").
    if [ "$DYNAMIC" = 0 ] && command -v ldd >/dev/null 2>&1; then
        local ldd_out
        for binary in cryo cryoc cryolsp; do
            ldd_out="$(ldd "${stage}/bin/${binary}" 2>&1 || true)"
            if echo "$ldd_out" | grep -qiE 'LLVM|clang'; then
                echo "error: shipped ${binary} still links libLLVM or libclang dynamically" >&2; exit 1
            fi
            if ! echo "$ldd_out" | grep -qiE 'not a dynamic executable|not a valid dynamic program|statically linked'; then
                echo "error: shipped ${binary} is not fully static; ldd reports:" >&2
                echo "$ldd_out" >&2; exit 1
            fi
        done
    fi

    stage_common "$stage"
    if [ "$DYNAMIC" = 0 ]; then stage_static_library_notices "$stage"; fi
    stage_runtime "$stage"
    stage_clang_headers "$stage" "$("${CRYO_LLVM_CONFIG:-llvm-config-${LLVM_MAJOR}}" --libdir)/clang/${LLVM_MAJOR}"
    cp "${ROOT}/scripts/install-dependencies.sh" "${stage}/install-dependencies.sh"
    chmod +x "${stage}/install-dependencies.sh"

    if host_is linux; then smoke_stage "$stage" "cryo" 0; else smoke_stage "$stage" "cryo" 1; fi

    if [ "$DYNAMIC" = 0 ]; then stage_relink_kit "$stage" "$capture"; rm -rf "$capture"; fi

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

    # A Windows host builds the programs natively; any other cross-builds
    # them with the host compiler.
    local exe="${ROOT}/compiler/build/cryoc.exe"
    if host_is windows; then
        echo "[build-release] building cryoc.exe"
        make -C "$ROOT" cryoc >/dev/null
        [ -f "$exe" ] || { echo "error: cryoc.exe not produced at $exe" >&2; exit 1; }
        stage_program "$stage" "$exe" tools/CryoTool cryo.exe
        stage_program "$stage" "$exe" tools/CryoLSP cryolsp.exe
    else
        echo "[build-release] cross-building cryoc.exe"
        make -C "$ROOT" cryo-exe >/dev/null
        [ -f "$exe" ] || { echo "error: cryoc.exe not produced at $exe" >&2; exit 1; }
        local project
        for project in tools/CryoTool:cryo.exe tools/CryoLSP:cryolsp.exe; do
            CRYO_CC="clang-20 --target=x86_64-w64-mingw32 -fuse-ld=lld" \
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

    stage_common "$stage"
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

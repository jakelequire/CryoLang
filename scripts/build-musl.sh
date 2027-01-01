#!/usr/bin/env bash
#
# build-musl - build the C library of a Linux program without glibc, which
# Cryo's linker puts whole into the program (x86_64-unknown-linux-musl).
#
#   scripts/build-musl.sh            # -> lib/musl/x86_64
#   scripts/build-musl.sh --force    # rebuild it
#   scripts/build-musl.sh --output=<directory>   # write it there, over what is there
#
# The directory holds:
#   libc.a, crti.o, crtn.o, include/   musl, with the security patches its release
#                     page names for the version (scripts/musl-patches)
#   rcrt1.o, crt1.o   what starts a program: one that runs wherever it is loaded,
#                     and one that is linked for a fixed address
#   libm.a, libpthread.a, ...   empty, for a program that names a part of the C
#                     library, which musl has whole in libc.a
#   libunwind.a       LLVM's unwinder, which carries a panic up the stack
#   libbuiltins.a     LLVM's helper functions that a C compiler calls
#
# It is the same on every host: a clang compiles it for Linux, which needs no
# header and no library of the system it runs on.  On Windows, run it in Git
# Bash; the clang is that of .toolchains (scripts/fetch-windows-llvm.sh).
#
# Requires (host): clang-N and llvm-N on Linux, GNU make, patch, curl, tar (xz).
# The versions and the digests come from scripts/llvm-version.env.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=llvm-version.env
. "${ROOT}/scripts/llvm-version.env"

PROCESSOR=x86_64
OUTPUT="${ROOT}/lib/musl/${PROCESSOR}"

force=0
for arg in "$@"; do
    case "$arg" in
        -f|--force) force=1 ;;
        --output=*) OUTPUT="${arg#--output=}"; force=1 ;;
        -h|--help)  sed -n '3,25p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "build-musl: unknown argument $arg (try --help)" >&2; exit 2 ;;
    esac
done

# The archive of musl itself is written last.
if [ -f "${OUTPUT}/libc.a" ] && [ "$force" = 0 ]; then
    echo "[musl] ${OUTPUT} already built (--force rebuilds it)"
    exit 0
fi

case "$(uname -s)" in
    # A Windows program is given no path of Git Bash's own (/c/...).
    MINGW*|MSYS*|CYGWIN*) TOOLS="$(cygpath -m "$ROOT")/.toolchains/llvm-mingw/bin"
                          CLANG="${TOOLS}/clang.exe" ARCHIVER="${TOOLS}/llvm-ar.exe" ;;
    *)                    CLANG="clang-${LLVM_MAJOR}" ARCHIVER="llvm-ar-${LLVM_MAJOR}" ;;
esac
for tool in "$CLANG" "$ARCHIVER" make patch curl; do
    command -v "$tool" >/dev/null 2>&1 || { echo "error: ${tool} not found, which scripts/build-musl.sh needs" >&2; exit 1; }
done
CC="${CLANG} --target=${PROCESSOR}-linux-musl"
# The code runs wherever it is loaded, and so at a fixed address too.
CODE="-O2 -fPIE -ffunction-sections -fdata-sections"

mkdir -p "$(dirname "$OUTPUT")"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
JOBS="$(nproc)"

fetch_source() {
    # $1 = where the file is, $2 = its sha256.
    local file="${1##*/}"
    echo "[musl] fetching ${file}"
    curl -fsSL --retry 5 --retry-all-errors -o "${WORK}/${file}" "$1"
    echo "$2  ${WORK}/${file}" | sha256sum -c --quiet - \
        || { echo "error: ${file} does not match its digest in scripts/llvm-version.env" >&2; exit 1; }
    tar -xf "${WORK}/${file}" -C "$WORK"
}
LLVM_RELEASE="https://github.com/llvm/llvm-project/releases/download/llvmorg-${LLD_SOURCE_VERSION}"
fetch_source "https://musl.libc.org/releases/musl-${MUSL_VERSION}.tar.gz" "$MUSL_SHA256"
fetch_source "${LLVM_RELEASE}/libunwind-${LLD_SOURCE_VERSION}.src.tar.xz" "$LIBUNWIND_SOURCE_SHA256"
fetch_source "${LLVM_RELEASE}/compiler-rt-${LLD_SOURCE_VERSION}.src.tar.xz" "$COMPILER_RT_SOURCE_SHA256"

compile() {
    # $1 = the directory of the sources, $2 = the archive their objects are
    # for, $3 = the flags, then the sources.
    local directory="$1" objects="${MADE}/$2.objects" flags="$3"
    shift 3
    mkdir -p "$objects"
    export CC
    ( cd "$directory" && printf '%s\n' "$@" | xargs -P "$JOBS" -I '{}' \
        bash -c '$CC $1 -c "$3" -o "$2/$(printf %s "${3%.*}" | tr / _).o"' build-musl "$flags" "$objects" '{}' )
}

archive() {
    # $1 = the archive to make of the objects compiled for it.
    ( cd "${MADE}/$1.objects" && "$ARCHIVER" rcsD "../$1" *.o )
    rm -r "${MADE}/$1.objects"
}

MADE="${WORK}/made"
mkdir -p "$MADE"
echo "[musl] compiling musl ${MUSL_VERSION}"
(
    cd "${WORK}/musl-${MUSL_VERSION}"
    for patch in "${ROOT}"/scripts/musl-patches/*.patch; do patch -p1 -s < "$patch"; done
    cmp COPYRIGHT "${ROOT}/MUSL-LICENSE.txt" \
        || { echo "error: MUSL-LICENSE.txt, which ships with every release, is not the license of musl ${MUSL_VERSION}" >&2; exit 1; }
    CC="$CC" CFLAGS="$CODE" AR="$ARCHIVER" ./configure --target="${PROCESSOR}-linux-musl" --disable-shared --prefix=/ > configure.log \
        || { cat configure.log >&2; exit 1; }
    # The archive's command line names every object, which is longer than
    # Windows takes, so the objects are listed in a file.
    cat > objects.mak <<'MAKE'
include Makefile
objects.list: $(AOBJS)
	$(file >$@,$(AOBJS))
MAKE
    make -f objects.mak -j "$JOBS" objects.list lib/rcrt1.o lib/crt1.o lib/crti.o lib/crtn.o > make.log 2>&1 || { tail -n 20 make.log >&2; exit 1; }
    "$ARCHIVER" rcsD "../made/libc.a" @objects.list
    cp lib/rcrt1.o lib/crt1.o lib/crti.o lib/crtn.o "$MADE"
    # A header of the processor's stands before the one all share.
    mkdir -p "${MADE}/include/bits"
    cp -R include/. "${MADE}/include"
    cp arch/generic/bits/*.h "${MADE}/include/bits"
    cp "arch/${PROCESSOR}"/bits/*.h obj/include/bits/*.h "${MADE}/include/bits"
    find "${MADE}/include" -name '*.in' -delete
)

# The other two see musl's headers, then the compiler's own.
CODE="${CODE} -nostdinc -isystem ${MADE}/include -isystem $("$CLANG" -print-resource-dir)/include -w"

echo "[musl] compiling the unwinder"
UNWINDER="${WORK}/libunwind-${LLD_SOURCE_VERSION}.src/src"
# A panic passes through its first functions, so they have tables themselves.
CODE_OF_UNWINDER="${CODE} -I../include -DNDEBUG -D_LIBUNWIND_IS_NATIVE_ONLY -funwind-tables"
compile "$UNWINDER" libunwind.a "${CODE_OF_UNWINDER} -std=c++17 -fno-exceptions -fno-rtti -nostdinc++" libunwind.cpp
compile "$UNWINDER" libunwind.a "${CODE_OF_UNWINDER} -std=c99 -fexceptions" UnwindLevel1.c UnwindLevel1-gcc-ext.c
compile "$UNWINDER" libunwind.a "$CODE_OF_UNWINDER" UnwindRegistersRestore.S UnwindRegistersSave.S
archive libunwind.a

echo "[musl] compiling the helper functions"
BUILTINS="${WORK}/compiler-rt-${LLD_SOURCE_VERSION}.src/lib/builtins"
# Every function but those of other systems and processors, and those that musl
# or the unwinder's user has: start files, atomics, and the personality of C.
mapfile -t sources < <(cd "$BUILTINS" && find . -maxdepth 1 -name '*.c' | sed 's|^\./||' \
    | grep -vE '^(apple_versioning|atomic.*|clear_cache|crtbegin|crtend|emutls|enable_execute_stack|eprintf|gcc_personality_v0|os_version_check)\.c$' | LC_ALL=C sort)
compile "$BUILTINS" libbuiltins.a "${CODE} -std=c11 -fno-builtin -fvisibility=hidden -DVISIBILITY_HIDDEN" "${sources[@]}" cpu_model/x86.c
archive libbuiltins.a

for part in m pthread rt dl util crypt resolv xnet; do printf '!<arch>\n' > "${MADE}/lib${part}.a"; done

rm -rf "$OUTPUT"
mkdir -p "$OUTPUT"
mv "${MADE}/libc.a" "${WORK}/libc.a"
mv "${MADE}"/* "$OUTPUT"
mv "${WORK}/libc.a" "$OUTPUT"
echo "[musl] wrote ${OUTPUT}"

#!/usr/bin/env bash
#
# build-lld - build LLD, the linker every Cryo program is linked with, as one
# Linux program that needs no LLVM installed.
#
#   scripts/build-lld.sh            # -> lib/lld/ld.lld
#   scripts/build-lld.sh --force    # rebuild it
#   scripts/build-lld.sh --output=<file>   # write it there, over what is there
#
# LLVM's own Linux release holds an LLD that loads the system's libxml2, in a
# version newer systems no longer have, and every backend LLVM knows.  This
# compiles LLD's sources, from the official source release of the SAME version
# as the installed LLVM, against the installed LLVM archives, with the
# backends of the processors Cryo has.  A backend is used for link-time
# optimization alone: LLD links objects of every processor without one.
#
# A Windows LLD is the official one, which scripts/fetch-windows-llvm.sh puts
# in the same place.
#
# The link runs through CRYO_CC (default cc), as a compiler's does, so a
# release gives both the same C library to run on.
#
# With a CXX and a CRYO_CC that compile for another processor, and a
# CRYO_LLVM_CONFIG that answers for its LLVM, it builds that processor's LLD
# (scripts/build-release.sh linux-aarch64).
#
# Requires (host): llvm-N-dev, a C++ compiler (c++ / CXX), the archives of the
# libraries LLVM uses (libzstd-dev, zlib1g-dev), curl, tar (xz).
# N and the source digests come from scripts/llvm-version.env.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=llvm-version.env
. "${ROOT}/scripts/llvm-version.env"

PROGRAM="${ROOT}/lib/lld/ld.lld"
# The llvm-config the link reads its LLVM archives from.
LLVM_CONFIG="${CRYO_LLVM_CONFIG:-llvm-config-${LLVM_MAJOR}}"
CXX="${CXX:-c++}"
BACKENDS=(X86 AArch64)

force=0
for arg in "$@"; do
    case "$arg" in
        -f|--force) force=1 ;;
        --output=*) PROGRAM="${arg#--output=}"; force=1 ;;
        -h|--help)  sed -n '3,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "build-lld: unknown argument $arg (try --help)" >&2; exit 2 ;;
    esac
done

if [ -f "$PROGRAM" ] && [ "$force" = 0 ]; then
    echo "[lld] ${PROGRAM} already built (--force rebuilds it)"
    exit 0
fi

command -v "$LLVM_CONFIG" >/dev/null 2>&1 \
    || { echo "error: ${LLVM_CONFIG} not found - install llvm-${LLVM_MAJOR}-dev or set CRYO_LLVM_CONFIG" >&2; exit 1; }
INSTALLED="$("$LLVM_CONFIG" --version)"
# LLD's sources use LLVM's C++ headers, whose declarations change between
# releases.
if [ "$INSTALLED" != "$LLD_SOURCE_VERSION" ]; then
    echo "error: the installed LLVM is ${INSTALLED}, but scripts/llvm-version.env pins the LLD source ${LLD_SOURCE_VERSION}; update LLD_SOURCE_VERSION and its digests together" >&2
    exit 1
fi
TABLEGEN="$("$LLVM_CONFIG" --bindir)/llvm-tblgen"
INCLUDE="$("$LLVM_CONFIG" --includedir)"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fetch_source() {
    # $1 = the source release's name, $2 = its sha256.
    local asset="$1-${LLD_SOURCE_VERSION}.src.tar.xz"
    echo "[lld] fetching ${asset}"
    curl -fsSL --retry 5 --retry-all-errors -o "${WORK}/${asset}" \
        "https://github.com/llvm/llvm-project/releases/download/llvmorg-${LLD_SOURCE_VERSION}/${asset}"
    echo "$2  ${WORK}/${asset}" | sha256sum -c --quiet - \
        || { echo "error: ${asset} does not match its digest in scripts/llvm-version.env" >&2; exit 1; }
    tar -xJf "${WORK}/${asset}" -C "$WORK"
}
fetch_source lld "$LLD_SOURCE_SHA256"
# The Mach-O linker reads libunwind's header of Apple's unwind tables.
fetch_source libunwind "$LIBUNWIND_SOURCE_SHA256"
SRC="${WORK}/lld-${LLD_SOURCE_VERSION}.src"

# The lists of backends LLD starts, found before LLVM's own, which name every
# one.
mkdir -p "${WORK}/include/llvm/Config"
for backend in "${BACKENDS[@]}"; do
    echo "LLVM_TARGET(${backend})"       >> "${WORK}/include/llvm/Config/Targets.def"
    echo "LLVM_ASM_PRINTER(${backend})"  >> "${WORK}/include/llvm/Config/AsmPrinters.def"
    echo "LLVM_ASM_PARSER(${backend})"   >> "${WORK}/include/llvm/Config/AsmParsers.def"
done
for list in Targets:LLVM_TARGET AsmPrinters:LLVM_ASM_PRINTER AsmParsers:LLVM_ASM_PARSER; do
    echo "#undef ${list#*:}" >> "${WORK}/include/llvm/Config/${list%%:*}.def"
done
echo "#define LLD_VERSION_STRING \"${LLD_SOURCE_VERSION}\"" > "${SRC}/include/lld/Common/Version.inc"
# What names a revision of a checkout; a source release has none.
: > "${WORK}/include/VCSVersion.inc"

# Each linker's options are a table of its own, named alike.
for linker in ELF COFF MinGW MachO wasm; do
    "$TABLEGEN" -gen-opt-parser-defs -I "$INCLUDE" -o "${SRC}/${linker}/Options.inc" "${SRC}/${linker}/Options.td"
done
cp "${ROOT}/scripts/lld-without-manifests.cpp" "${SRC}/COFF/"
# The program's `main`, as LLVM's build writes one for each of its tools.
cat > "${SRC}/tools/lld/main.cpp" <<'MAIN'
#include "llvm/Support/InitLLVM.h"
#include "llvm/Support/LLVMDriver.h"
int lld_main(int, char **, const llvm::ToolContext &);
int main(int argc, char **argv) {
  llvm::InitLLVM program(argc, argv);
  return lld_main(argc, argv, {argv[0], nullptr, false});
}
MAIN

{
    echo "-I${WORK}/include -I${SRC}/include -I${WORK}/libunwind-${LLD_SOURCE_VERSION}.src/include"
    "$LLVM_CONFIG" --cxxflags
    echo "-O2 -w -ffunction-sections -fdata-sections"
} > "${WORK}/flags"
mapfile -t sources < <(cd "$SRC" && find Common ELF COFF MinGW MachO wasm tools/lld -name '*.cpp' | LC_ALL=C sort)
echo "[lld] compiling ${#sources[@]} sources"
# A linker's sources find its options, and those of its processors its
# headers, in its own directory.
export CXX WORK
( cd "$SRC" && printf '%s\n' "${sources[@]}" | xargs -P "$(nproc)" -I '{}' \
    bash -c 'source="$1"; "$CXX" -I"${source%%/*}" "@${WORK}/flags" -c "$source" -o "${WORK}/$(printf %s "${source%.cpp}" | tr / _).o"' build-lld '{}' )

# Each library named as its archive, but for the C library's.
mapfile -t components < <(printf '%s\n' "${BACKENDS[@]}" | tr '[:upper:]' '[:lower:]')
libraries=()
for flag in $("$LLVM_CONFIG" --link-static --ldflags --libs --system-libs \
        "${components[@]}" bitreader bitwriter cgdata debuginfodwarf debuginfopdb libdriver lto objcarcopts \
        option passes profiledata textapi windowsdriver); do
    case "$flag" in
        -lc|-lm|-ldl|-lrt|-lpthread) libraries+=("$flag") ;;
        -l*) libraries+=("-l:lib${flag#-l}.a") ;;
        *)   libraries+=("$flag") ;;
    esac
done
echo "[lld] linking"
mkdir -p "$(dirname "$PROGRAM")"
# shellcheck disable=SC2086 # CRYO_CC is a command line
${CRYO_CC:-cc} -o "${PROGRAM}.partial" "${WORK}"/*.o -Wl,--gc-sections -Wl,--start-group "${libraries[@]}" -Wl,--end-group \
    -l:libstdc++.a -lm
"$("$CXX" -print-prog-name=strip)" "${PROGRAM}.partial"
mv "${PROGRAM}.partial" "$PROGRAM"
if [ "$(readelf -h "$PROGRAM" | sed -n 's/^ *Machine: *//p')" = "$(readelf -h /proc/self/exe | sed -n 's/^ *Machine: *//p')" ]; then
    echo "[lld] wrote ${PROGRAM}: $("$PROGRAM" --version)"
else
    echo "[lld] wrote ${PROGRAM}, for $("$CXX" -dumpmachine)"
fi

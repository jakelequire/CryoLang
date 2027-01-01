#!/usr/bin/env bash
#
# build-deb - package a Linux release tarball as a Debian package.
#
#   scripts/build-deb.sh dist/cryo-<ver>-linux-<processor>.tar.gz [--revision N]
#       -> dist/cryo_<debian-version>_<architecture>.deb
#
# The architecture, amd64 or arm64, is that of the tarball's programs.
#
# The package installs the release tree as /usr/lib/cryo, its licenses moved
# to /usr/share/doc/cryo where Debian keeps them (the copyright file names
# Cryo's and LLVM's), the manual pages scripts/packaging/*.1, with
# /usr/bin/cryo, cryoc and cryolsp linking into it: the compiler finds its
# stdlib and runtime beside the binary the link names, and the tree is
# marked shipped, so a build only reads it and builds any archive it lacks
# in the user's cache.  The C toolchain every link needs is a dependency, and
# so is OpenSSL, which the tool loads, so apt installs them with the package.
#
# The Debian version is the release's with `-` before a pre-release written
# `~` (1.0.0-alpha -> 1.0.0~alpha, which sorts before 1.0.0), and the
# revision (default 1) after a `-`.
#
# Needs dpkg-deb, readelf and gzip; run on Linux.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="${ROOT}/dist"
TARBALL=""
REVISION=1
MAINTAINER="${DEB_MAINTAINER:-CryoLang <packages@cryolang.org>}"

while [ $# -gt 0 ]; do
    case "$1" in
        --revision) REVISION="$2"; shift 2 ;;
        --revision=*) REVISION="${1#--revision=}"; shift ;;
        -h|--help) sed -n '3,21p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) echo "build-deb.sh: unknown argument $1" >&2; exit 2 ;;
        *) TARBALL="$1"; shift ;;
    esac
done
[ -n "$TARBALL" ] && [ -f "$TARBALL" ] || { echo "usage: build-deb.sh <linux release tarball> [--revision N]" >&2; exit 2; }
command -v dpkg-deb >/dev/null 2>&1 || { echo "error: dpkg-deb is required" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "${work}/tree"
tar -xzf "$TARBALL" -C "${work}/tree" --strip-components=1
for required in bin/cryo bin/cryoc bin/cryolsp lib/lld/ld.lld lib/musl/x86_64/libc.a stdlib/.bin/shipped runtime/.bin/shipped VERSION LICENSE \
                THIRD_PARTY_LICENSES/LLVM-LICENSE.txt THIRD_PARTY_LICENSES/UNICODE-LICENSE.txt THIRD_PARTY_LICENSES/MUSL-LICENSE.txt; do
    [ -e "${work}/tree/${required}" ] || { echo "error: the tarball holds no ${required}" >&2; exit 1; }
done

machine="$(readelf -h "${work}/tree/bin/cryoc" | sed -n 's/^ *Machine: *//p')"
case "$machine" in
    *X86-64) ARCHITECTURE=amd64 ;;
    AArch64) ARCHITECTURE=arm64 ;;
    *) echo "error: no package is made for the processor of the tarball's cryoc: ${machine}" >&2; exit 1 ;;
esac

RELEASE="$(cat "${work}/tree/VERSION")"
VERSION="$(printf '%s' "$RELEASE" | sed 's/-/~/')-${REVISION}"
# A tarball from `build-release.sh linux --dynamic` loads LLVM's shared
# libraries, which the package then depends on; it is named `-dynamic` so
# no release ships it.
DEPENDS="gcc, libc6-dev"
# The programs load the system's glibc and libgcc, and the tool its OpenSSL: no
# older glibc than the newest of its symbols one of them asks for.
GLIBC="$(readelf -V "${work}/tree/bin/cryo" "${work}/tree/bin/cryoc" "${work}/tree/bin/cryolsp" "${work}/tree/lib/lld/ld.lld" | grep -oE 'GLIBC_[0-9]+(\.[0-9]+)+' | sed 's/GLIBC_//' | sort -uV | tail -1)"
[ -n "$GLIBC" ] || { echo "error: the tarball's programs name no glibc version" >&2; exit 1; }
DEPENDS="${DEPENDS}, libc6 (>= ${GLIBC}), libgcc-s1, libssl3"
SUFFIX=""
needed="$(readelf -d "${work}/tree/bin/cryoc" | grep NEEDED || true)"
case "$needed" in *libLLVM*) DEPENDS="${DEPENDS}, libllvm20"; SUFFIX="-dynamic" ;; esac
case "$needed" in *libclang*) DEPENDS="${DEPENDS}, libclang1-20"; SUFFIX="-dynamic" ;; esac
package="${work}/package"
mkdir -p "${package}/DEBIAN" "${package}/usr/lib" "${package}/usr/bin" "${package}/usr/share/doc/cryo"
mv "${work}/tree" "${package}/usr/lib/cryo"
# The licenses live in the package's documentation, where Debian looks.
mv "${package}/usr/lib/cryo/LICENSE" "${work}/LICENSE"
third_party="${work}/THIRD_PARTY_LICENSES"
mv "${package}/usr/lib/cryo/THIRD_PARTY_LICENSES" "$third_party"
for binary in cryo cryoc cryolsp; do ln -s "../lib/cryo/bin/${binary}" "${package}/usr/bin/${binary}"; done

llvm_license="${third_party}/LLVM-LICENSE.txt"
{
    echo "Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/"
    echo "Upstream-Name: cryo"
    echo "Upstream-Contact: ${MAINTAINER}"
    echo "Source: https://github.com/jakelequire/CryoLang"
    echo
    echo "Files: *"
    echo "Copyright: 2025-2026 Jacob LeQuire"
    echo "License: Apache-2.0"
    echo
    echo "Files: usr/lib/cryo/bin/cryoc usr/lib/cryo/bin/cryolsp usr/lib/cryo/lib/lld/ld.lld"
    echo "Copyright: 2003-2025 LLVM Project contributors"
    echo "License: Apache-2.0 with LLVM exception"
    echo "Comment: cryoc and cryolsp link LLVM and libclang, and ld.lld is LLD, the"
    echo " LLVM Project's linker, which links LLVM.  The LLVM Project's"
    echo " whole license, with its legacy terms and the notices of the third-party"
    echo " code it holds, is /usr/share/doc/cryo/THIRD_PARTY_LICENSES/LLVM-LICENSE.txt."
    echo
    echo "Files: usr/lib/cryo/bin/cryo"
    echo "Copyright: 2016-2025 Meta Platforms, Inc. and affiliates"
    echo "License: BSD-3-clause"
    echo "Comment: cryo links zstd, whose license is"
    echo " /usr/share/doc/cryo/THIRD_PARTY_LICENSES/ZSTD-LICENSE.txt."
    echo
    echo "Files: usr/lib/cryo/lib/musl/*"
    echo "Copyright: 2005-2020 Rich Felker, et al."
    echo "License: Expat"
    echo "Comment: musl, the C library of a program for Linux with musl.  Its whole"
    echo " license, with the notices of the code it holds, is"
    echo " /usr/share/doc/cryo/THIRD_PARTY_LICENSES/MUSL-LICENSE.txt."
    echo
    echo "Files: usr/lib/cryo/lib/musl/x86_64/libunwind.a"
    echo " usr/lib/cryo/lib/musl/x86_64/libbuiltins.a"
    echo "Copyright: 2003-2025 LLVM Project contributors"
    echo "License: Apache-2.0 with LLVM exception"
    echo
    echo "Files: usr/lib/cryo/stdlib/core/unicode_tables.cryo"
    echo "Copyright: 1991-2026 Unicode, Inc."
    echo "License: Unicode-3.0"
    echo "Comment: The tables are written from the Unicode Character Database."
    echo
    echo "License: Unicode-3.0"
    # The whole text, each line indented one space, a blank line written ` .`.
    awk '/^[[:space:]]*$/ {print " ."; next} {print " " $0}' "${third_party}/UNICODE-LICENSE.txt"
    echo
    echo "License: Expat"
    # The license itself, which a line of dashes ends in musl's file.
    sed -n '/^Copyright/,$p' "${third_party}/MUSL-LICENSE.txt" | sed '/^---/,$d' \
        | awk '/^[[:space:]]*$/ {print " ."; next} {print " " $0}'
    echo
    echo "License: Apache-2.0"
    echo " On Debian systems the full text of the Apache License, Version 2.0 is"
    echo " in /usr/share/common-licenses/Apache-2.0."
    echo
    echo "License: BSD-3-clause"
    echo " On Debian systems the full text of the license is in"
    echo " /usr/share/common-licenses/BSD, and zstd's own copy is the file above."
    echo
    echo "License: Apache-2.0 with LLVM exception"
    echo " On Debian systems the full text of the Apache License, Version 2.0 is"
    echo " in /usr/share/common-licenses/Apache-2.0.  LLVM's exceptions to it:"
    # The exceptions as LLVM's license states them, from their heading to the
    # next ==== rule: each line indented one space, a blank line written ` .`.
    awk '/^---- LLVM Exceptions/ {on=1}
         on && /^====/ {exit}
         on && /^[[:space:]]*$/ {blank=1; next}
         on {print (blank ? " .\n " : " ") $0; blank=0}' "$llvm_license"
} > "${package}/usr/share/doc/cryo/copyright"
cp -r "$third_party" "${package}/usr/share/doc/cryo/THIRD_PARTY_LICENSES"
mkdir -p "${package}/usr/share/man/man1"
for page in cryo cryoc cryolsp; do
    gzip -9n < "${ROOT}/scripts/packaging/${page}.1" > "${package}/usr/share/man/man1/${page}.1.gz"
done
# A release's compiler, language server and linker hold LLVM on purpose, and the
# zlib it uses, so that they run where neither is installed; lintian is told so.
if [ -z "$SUFFIX" ]; then
    mkdir -p "${package}/usr/share/lintian/overrides"
    {
        echo "# The programs are self-contained by design: in cryoc, cryolsp and"
        echo "# ld.lld, LLVM and the libraries it uses (zlib among them) are"
        echo "# linked in, and libclang in the first two."
        for binary in bin/cryoc bin/cryolsp lib/lld/ld.lld; do
            echo "cryo: embedded-library zlib [usr/lib/cryo/${binary}]"
        done
    } > "${package}/usr/share/lintian/overrides/cryo"
fi
{
    echo "cryo (${VERSION}) unstable; urgency=medium"
    echo
    echo "  * Release ${RELEASE}."
    echo
    echo " -- ${MAINTAINER}  $(date -R)"
} | gzip -9n > "${package}/usr/share/doc/cryo/changelog.Debian.gz"

installed_kb="$(du -sk --exclude=DEBIAN "$package" | cut -f1)"
cat > "${package}/DEBIAN/control" <<EOF
Package: cryo
Version: ${VERSION}
Architecture: ${ARCHITECTURE}
Maintainer: ${MAINTAINER}
Installed-Size: ${installed_kb}
Depends: ${DEPENDS}
Section: devel
Priority: optional
Homepage: https://cryolang.org
Description: compiler for the Cryo programming language
 The cryo build tool, the cryoc compiler, its standard library and
 runtime, and the cryolsp language server.  Programs are linked with the LLD
 linker, which the package holds, run by the system's C compiler.
EOF

chmod -R u=rwX,go=rX "$package"
chmod 0755 "${package}/usr/lib/cryo/bin/cryo" "${package}/usr/lib/cryo/bin/cryoc" "${package}/usr/lib/cryo/bin/cryolsp" "${package}/usr/lib/cryo/lib/lld/ld.lld" "${package}/usr/lib/cryo/install-dependencies.sh"
mkdir -p "$DIST"
deb="${DIST}/cryo_${VERSION}_${ARCHITECTURE}${SUFFIX}.deb"
dpkg-deb --root-owner-group -Zxz --build "$package" "$deb"
( cd "$DIST" && sha256sum "$(basename "$deb")" > "$(basename "$deb").sha256" )
echo "[build-deb] wrote ${deb#$ROOT/}"

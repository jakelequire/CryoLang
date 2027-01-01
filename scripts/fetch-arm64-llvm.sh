#!/usr/bin/env bash
#
# fetch-arm64-llvm - put what an ARM64 Linux compiler is linked against below
# .toolchains/, so that an x86-64 Linux host can build the ARM64 release
# (scripts/build-release.sh linux-aarch64).
#
#   scripts/fetch-arm64-llvm.sh            # -> .toolchains/linux-aarch64/
#   scripts/fetch-arm64-llvm.sh --force    # fetch it again
#
# It writes:
#     sysroot/          the C library, LLVM, libclang, OpenSSL and the libraries
#                       LLVM uses, as an ARM64 system has them
#     sysroot/packages  a line for each static archive there: its path, and the
#                       package it is from, whose notice a release ships
#     bin/llvm-config   answers for the LLVM of the sysroot (CRYO_LLVM_CONFIG)
#
# The packages are this system's own, for the other processor: LLVM's from
# apt.llvm.org, the others from ports.ubuntu.com.  apt fetches them and checks
# its signatures and digests with the keys this host has already; nothing is
# installed, and no root is needed.  An ARM64 llvm-config cannot run here, so
# this host's answers in its place: the two are one version of one packaging,
# which is checked, and differ in where they are.
#
# About 160 MB are fetched, and 1.2 GB written.
#
# Requires (host): Ubuntu 24.04, llvm-N-dev from apt.llvm.org, apt-get, dpkg-deb.  N
# comes from scripts/llvm-version.env.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=llvm-version.env
. "${ROOT}/scripts/llvm-version.env"

PREFIX="${ROOT}/.toolchains/linux-aarch64"
SYSROOT="${PREFIX}/sysroot"
force=0
for arg in "$@"; do
    case "$arg" in
        -f|--force) force=1 ;;
        -h|--help)  sed -n '3,27p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "fetch-arm64-llvm: unknown argument $arg (try --help)" >&2; exit 2 ;;
    esac
done

if [ -f "${SYSROOT}/packages" ] && [ "$force" = 0 ]; then
    echo "[arm64-llvm] ${PREFIX} is there already (--force fetches it again)"
    exit 0
fi

. /etc/os-release
[ "${ID:-} ${VERSION_ID:-}" = "ubuntu 24.04" ] \
    || { echo "error: this takes the ARM64 packages of Ubuntu 24.04, and this host is ${PRETTY_NAME:-another system}" >&2; exit 1; }
HOST_LLVM="llvm-config-${LLVM_MAJOR}"
command -v "$HOST_LLVM" >/dev/null 2>&1 \
    || { echo "error: ${HOST_LLVM} not found - install llvm-${LLVM_MAJOR}-dev from apt.llvm.org" >&2; exit 1; }
LLVM_KEY=""
for key in /etc/apt/trusted.gpg.d/apt.llvm.org.asc /etc/apt/keyrings/apt.llvm.org.asc; do
    if [ -f "$key" ]; then LLVM_KEY="$key"; break; fi
done
[ -n "$LLVM_KEY" ] \
    || { echo "error: no key of apt.llvm.org in /etc/apt, where https://apt.llvm.org/llvm.sh puts it" >&2; exit 1; }
UBUNTU_KEY=/usr/share/keyrings/ubuntu-archive-keyring.gpg

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# An apt of its own, which knows ARM64's packages alone and nothing of what is
# installed here.
mkdir -p "${WORK}/state/lists/partial" "${WORK}/cache/archives/partial" "${WORK}/packages"
: > "${WORK}/status"
{
    echo "deb [arch=arm64 signed-by=${LLVM_KEY}] http://apt.llvm.org/${VERSION_CODENAME}/ llvm-toolchain-${VERSION_CODENAME}-${LLVM_MAJOR} main"
    for suite in "" -updates -security; do
        echo "deb [arch=arm64 signed-by=${UBUNTU_KEY}] http://ports.ubuntu.com/ubuntu-ports ${VERSION_CODENAME}${suite} main universe"
    done
} > "${WORK}/sources.list"
apt=(apt-get -q -o "Dir::Etc::sourcelist=${WORK}/sources.list" -o Dir::Etc::sourceparts=- -o "Dir::State=${WORK}/state"
     -o "Dir::State::status=${WORK}/status" -o "Dir::Cache=${WORK}/cache" -o APT::Architecture=arm64
     -o APT::Architectures=arm64 -o APT::Sandbox::User= -o Acquire::Languages=none)

packages=(libc6 libc6-dev linux-libc-dev libgcc-s1 libstdc++6
          "libllvm${LLVM_MAJOR}" "llvm-${LLVM_MAJOR}-dev" "libclang1-${LLVM_MAJOR}" "libclang-${LLVM_MAJOR}-dev"
          "clang-${LLVM_MAJOR}" "libclang-common-${LLVM_MAJOR}-dev" "libpolly-${LLVM_MAJOR}-dev"
          libssl3t64 libssl-dev zlib1g zlib1g-dev libzstd1 libzstd-dev libxml2 libxml2-dev
          libicu74 libicu-dev liblzma5 libedit2 libffi8 libtinfo6 libbsd0 libmd0)
echo "[arm64-llvm] fetching ${#packages[@]} packages"
"${apt[@]}" update >/dev/null
( cd "${WORK}/packages" && "${apt[@]}" download "${packages[@]}" >/dev/null )

echo "[arm64-llvm] unpacking them"
rm -rf "$PREFIX"
# The one directory of the libraries has two names, and the C library's own
# linker script says the shorter.
mkdir -p "${SYSROOT}/usr/lib" "${PREFIX}/bin"
ln -s usr/lib "${SYSROOT}/lib"
for file in "${WORK}"/packages/*.deb; do
    name="$(dpkg-deb -f "$file" Package)"
    dpkg-deb --fsys-tarfile "$file" | tar -xf - -C "$SYSROOT" --keep-directory-symlink
    dpkg-deb --fsys-tarfile "$file" | tar -tf - | sed -n "s|^\./\(.*\.a\)\$|\1 ${name}|p" >> "${WORK}/archives"
done

LIBDIR="usr/lib/llvm-${LLVM_MAJOR}"
fetched="$(sed -n 's/^#define LLVM_VERSION_STRING "\(.*\)"$/\1/p' "${SYSROOT}/usr/include/llvm-${LLVM_MAJOR}/llvm/Config/llvm-config.h")"
[ "$fetched" = "$("$HOST_LLVM" --version)" ] \
    || { echo "error: apt.llvm.org has LLVM ${fetched} for ARM64, and this host's is $("$HOST_LLVM" --version); update this host's packages" >&2; exit 1; }
cat > "${PREFIX}/bin/llvm-config" <<CONFIG
#!/usr/bin/env bash
# This host's llvm-config, with the directories of the ARM64 LLVM.  Its programs
# are this host's: they run here.
case " \$* " in *" --bindir "*) exec ${HOST_LLVM} "\$@" ;; esac
answer="\$(${HOST_LLVM} "\$@")" || exit
printf '%s\n' "\${answer//\/${LIBDIR//\//\\/}/${SYSROOT//\//\\/}\/${LIBDIR//\//\\/}}"
CONFIG
chmod +x "${PREFIX}/bin/llvm-config"
# Written last: with it, all of this is there.
LC_ALL=C sort "${WORK}/archives" > "${SYSROOT}/packages"
echo "[arm64-llvm] wrote ${PREFIX}: LLVM ${fetched}"

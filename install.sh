#!/usr/bin/env bash
#
# Cryo Programming Language - installer.
#
# TWO modes:
#
#   PRODUCTION (default) - the one-liner target:
#       curl -fsSL https://cryolang.org/install.sh | bash
#     Downloads the release tarball for this processor, x86-64 or ARM64,
#     from GitHub Releases (or takes a local one with --archive), verifies its
#     sha256, installs it into ~/.cryo, and adds ~/.cryo/bin to PATH via your
#     shell rc.  An existing install is replaced whole.  The shipped programs hold
#     LLVM and load the system's C library, glibc 2.34 or newer, and `cryo`
#     its OpenSSL 3.  No repo checkout required.
#
#     Compiling a program links it with a C compiler.  After installing, the
#     installer builds a hello-world with the installed compiler; when that
#     fails it offers to install gcc with your package manager
#     (install-dependencies.sh, shipped in the install).
#
#   DEV (--dev) - for working in a cloned repo:
#       ./install.sh --dev
#     Copies the `cryo` and `cryoc` that `make cryo` built into a prefix
#     (default /usr/local), and symlinks <repo>/stdlib there.  They are
#     copied because a program finds its stdlib from the directory its own
#     file is in, and <repo>/compiler/build has none beside it.  `make
#     install` builds them and runs this; run it again after a change.
#
# The compiler finds its stdlib, runtime and linker beside itself
# (<bindir>/../stdlib, <bindir>/../runtime, <bindir>/../lib/lld, <bindir>/../lib/musl); no environment variable is set.
# `cryo version --verbose` names the binary that runs and the stdlib it uses.
#
# Usage: install.sh [options]
#   PRODUCTION:
#       --version=X.Y.Z   Install a specific version, a release (1.0.0) or a
#                         pre-release (1.0.0-alpha.4081); default: the latest
#                         release, and until the first, the latest alpha
#       --archive=FILE    Install this local release tarball (a sibling
#                         FILE.sha256, when present, is checked)
#       --prefix=DIR      Install root (default: ~/.cryo)
#       --uninstall       Remove the install, the PATH rc block, and the
#                         archives it built in the user's cache
#       --no-modify-path  Don't touch shell rc files (print the line instead)
#       --upgrade         What `cryo upgrade` runs: replace the install at
#                         --prefix without asking, and leave PATH alone
#   DEV (--dev):
#       --prefix=DIR      Install prefix (default: /usr/local)
#       --no-lsp          Skip the cryolsp symlink
#       --uninstall       Remove what the dev install put there
#   COMMON:
#   -y, --yes             Don't ask: confirm the install, and install a
#                         missing C compiler
#   -h, --help            Show usage and exit
#

set -euo pipefail

REPO_SLUG="jakelequire/CryoLang"

# ----------------------------------------------------------------------------
# Colors
# ----------------------------------------------------------------------------
RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
TEAL=$'\033[0;36m'
BLUE=$'\033[0;34m'
YELLOW=$'\033[0;33m'
BOLD=$'\033[1m'
RESET=$'\033[0m'

log_info()  { echo "${BLUE}${BOLD}[info]${RESET}    $*"; }
log_ok()    { echo "${GREEN}${BOLD}[ok]${RESET}      $*"; }
log_warn()  { echo "${YELLOW}${BOLD}[warn]${RESET}    $*"; }
log_error() { echo "${RED}${BOLD}[error]${RESET}   $*" >&2; }

die() { log_error "$*"; exit 1; }

print_banner() {
    echo -e "${TEAL}"
    echo -e "                  #               "
    echo -e "                = #^.             "
    echo -e "      =        ^# # #.            "
    echo -e "       ## ^##^# ##### #           "
    echo -e "       # ## # ## ### ## #         "
    echo -e "        ###^^# #(###=# #(=#       "
    echo -e "        ## # ## #   # ## #.#<     :::::::::  :::   :::  ::::::::   "
    echo -e "      ## # ## #       # ## # #.   :+:    :+: :+:   :+: :+:    :+:  "
    echo -e "   # # #-## #^                    +:+    +:+  +:+ +:+  +:+    +:+  "
    echo -e "   # # #=}# #<                    +#++:++#:    +#++:   +#+    +:+  "
    echo -e "      ## # ## #       # ## # #.   +#+    +#+    +#+    +#+    +#+  "
    echo -e "        ## # ## #   # ## #-#<     #+#    #+#    #+#    #+#    #+#  "
    echo -e "        ###<=# #(###=# #<^#       ###    ###    ###     ########   "
    echo -e "       # ## # ## ### ## #         "
    echo -e "       ## =##(# ##@## # "
    echo -e "      =        ^# # #.  "
    echo -e "                =.#<-  "
    echo -e "                  #   "
    echo -e "${RESET}"
    echo "${TEAL}${BOLD}                         Cryo Programming Language Installer${RESET}"
    echo
}

usage() {
    sed -n '3,54p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
}

# ----------------------------------------------------------------------------
# Args
# ----------------------------------------------------------------------------
ASSUME_YES=0
ACTION="install"
MODE="prod"
PREFIX=""               # mode-specific default resolved later
INSTALL_LSP=1
REQ_VERSION=""
ARCHIVE=""
MODIFY_PATH=1
UPGRADE=0

for arg in "$@"; do
    case $arg in
        -y|--yes)         ASSUME_YES=1 ;;
        --dev|--from-source) MODE="dev" ;;
        --prefix=*)       PREFIX="${arg#--prefix=}" ;;
        --archive=*)      ARCHIVE="${arg#--archive=}" ;;
        --version=*)      REQ_VERSION="${arg#--version=}" ;;
        --no-lsp)         INSTALL_LSP=0 ;;
        --no-modify-path) MODIFY_PATH=0 ;;
        --upgrade)        UPGRADE=1 ;;
        --uninstall)      ACTION="uninstall" ;;
        -h|--help)        usage ;;
        *)                die "unknown argument: $arg (try --help)" ;;
    esac
done

# ============================================================================
# PRODUCTION MODE - download a release tarball into ~/.cryo
# ============================================================================
prod_detect_target() {
    local os arch
    case "$(uname -s)" in
        Linux) os="linux" ;;
        Darwin) die "macOS is not supported by the v1 installer yet (no prebuilt artifact). Build from source: clone the repo and run './install.sh --dev'." ;;
        *) die "unsupported OS '$(uname -s)'. Cryo runs on Linux, and on Windows, where install.ps1 installs it." ;;
    esac
    case "$(uname -m)" in
        x86_64|amd64) arch="x86_64" ;;
        aarch64|arm64) arch="aarch64" ;;
        *) die "unsupported processor '$(uname -m)'. Cryo runs on x86-64 and ARM64." ;;
    esac
    echo "${os}-${arch}"
}

prod_latest_version() {
    # The newest release, and until the first one is published, the newest
    # pre-release (an alpha built from main): GitHub answers releases/latest
    # with 404 while only pre-releases exist, and lists releases newest
    # first.  Strips the tag's leading 'v'.
    command -v curl >/dev/null 2>&1 || die "curl is required to resolve the latest version (or pass --version=X.Y.Z)."
    local api="https://api.github.com/repos/${REPO_SLUG}/releases" answer status tag
    answer="$(curl -sSL -w '\n%{http_code}' "${api}/latest" 2>/dev/null)" \
        || die "could not reach GitHub to resolve the latest release. Pass --version=X.Y.Z explicitly."
    status="${answer##*$'\n'}"
    answer="${answer%$'\n'*}"
    case "$status" in
        200) ;;
        404) answer="$(curl -fsSL "${api}?per_page=1" 2>/dev/null)" \
                 || die "could not list the releases on GitHub. Pass --version=X.Y.Z explicitly." ;;
        *)   die "GitHub answered ${status} for the latest release. Pass --version=X.Y.Z explicitly." ;;
    esac
    tag="$(printf '%s\n' "$answer" | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 \
            | sed -E 's/.*"tag_name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/')"
    [ -n "$tag" ] || die "GitHub lists no release of Cryo yet. Pass --version=X.Y.Z explicitly."
    echo "${tag#v}"
}

prod_shell_rc() {
    # Best-effort shell rc for the user's login shell.
    case "$(basename "${SHELL:-/bin/bash}")" in
        zsh)  echo "$HOME/.zshrc" ;;
        bash) [ -f "$HOME/.bashrc" ] && echo "$HOME/.bashrc" || echo "$HOME/.profile" ;;
        *)    echo "$HOME/.profile" ;;
    esac
}

prod_add_path() {
    local bindir="$1" rc line marker
    rc="$(prod_shell_rc)"
    marker="# >>> cryo install (managed) >>>"
    line="export PATH=\"${bindir}:\$PATH\""
    if [ $MODIFY_PATH -eq 0 ]; then
        log_info "PATH not modified (--no-modify-path). Add this to your shell rc:"
        echo "    ${line}"
        return
    fi
    if [ -f "$rc" ] && grep -qF "$marker" "$rc"; then
        log_info "PATH entry already present in ${rc/#$HOME/\~}"
        return
    fi
    {
        echo "$marker"
        echo "$line"
        echo "# <<< cryo install (managed) <<<"
    } >> "$rc"
    log_ok "added ${bindir/#$HOME/\~} to PATH in ${rc/#$HOME/\~}"
    log_info "open a new shell or run:  source ${rc/#$HOME/\~}"
}

# Put back an install that was moved aside and that nothing replaced: the swap
# failed, or this run or an earlier one was stopped in it.
prod_restore() {
    if [ ! -e "$INSTALL_ROOT" ] && [ -e "${INSTALL_ROOT}.old" ]; then mv -T "${INSTALL_ROOT}.old" "$INSTALL_ROOT"; fi
}

prod_leave() {
    prod_restore || true
    rm -rf "$tmp" ${incoming:+"$incoming"}
}

prod_install() {
    command -v tar  >/dev/null 2>&1 || die "tar is required."
    command -v sha256sum >/dev/null 2>&1 || die "sha256sum is required."

    # `tmp` and `incoming` are global: the EXIT trap that removes them runs
    # after this returns.
    local target ver tarball url source
    target="$(prod_detect_target)"
    if [ -n "$ARCHIVE" ]; then
        [ -f "$ARCHIVE" ] || die "no archive at ${ARCHIVE}"
        tarball="$(basename "$ARCHIVE")"
        source="${ARCHIVE}"
    else
        command -v curl >/dev/null 2>&1 || die "curl is required."
        if [ -n "$REQ_VERSION" ]; then ver="${REQ_VERSION#v}"; else
            log_info "resolving latest release..."
            ver="$(prod_latest_version)"
        fi
        tarball="cryo-${ver}-${target}.tar.gz"
        url="https://github.com/${REPO_SLUG}/releases/download/v${ver}/${tarball}"
        source="${url}"
    fi

    prod_refuse_foreign "$INSTALL_ROOT"
    prod_refuse_foreign "${INSTALL_ROOT}.old"

    if [ $UPGRADE -eq 0 ]; then
        echo "This installer will:"
        echo "  • install ${source}"
        echo "  • verify its sha256 checksum"
        echo "  • replace the Cryo install at ${INSTALL_ROOT} with it, if there is one"
        echo "  • add ${INSTALL_ROOT}/bin to PATH via your shell rc"
        echo "  • check that this machine links programs, and offer to install a C compiler if not"
        echo
        if [ $ASSUME_YES -ne 1 ] && [ -t 0 ]; then
            read -r -p "Continue? [Y/n] " reply
            case "$reply" in n|N|no|NO) die "cancelled" ;; *) : ;; esac
        fi
    fi

    tmp="$(mktemp -d)"
    incoming=""
    trap prod_leave EXIT

    if [ -n "$ARCHIVE" ]; then
        cp "$ARCHIVE" "${tmp}/${tarball}"
        if [ -f "${ARCHIVE}.sha256" ]; then
            cp "${ARCHIVE}.sha256" "${tmp}/${tarball}.sha256"
        else
            log_warn "no ${ARCHIVE}.sha256 beside the archive; installing it unchecked"
        fi
    else
        log_info "downloading ${url}"
        curl -fSL --progress-bar -o "${tmp}/${tarball}" "$url" \
            || die "download failed - is v${ver} a published release for ${target}?"
        log_info "downloading checksum"
        curl -fsSL -o "${tmp}/${tarball}.sha256" "${url}.sha256" \
            || die "checksum download failed (${url}.sha256)."
    fi

    if [ -f "${tmp}/${tarball}.sha256" ]; then
        log_info "verifying checksum"
        ( cd "$tmp" && sha256sum -c "${tarball}.sha256" >/dev/null 2>&1 ) \
            || die "checksum mismatch - refusing to install ${tarball}."
        log_ok "checksum verified"
    fi

    # Extract into a staging dir (tarball wraps everything in one top dir).
    log_info "extracting"
    mkdir -p "${tmp}/stage"
    tar -xzf "${tmp}/${tarball}" -C "${tmp}/stage" --strip-components=1

    # Refuse to install a tarball that doesn't contain what we expect.
    local required
    for required in bin/cryo bin/cryoc bin/cryolsp lib/lld/ld.lld lib/musl/x86_64/libc.a stdlib/lib.cryo stdlib/.bin/shipped runtime/lib.cryo \
                    runtime/.bin/shipped install-dependencies.sh VERSION; do
        [ -e "${tmp}/stage/${required}" ] \
            || die "archive is missing ${required} - corrupted or unexpected layout, refusing to install."
    done
    ver="$(cat "${tmp}/stage/VERSION")"

    mkdir -p "$(dirname "$INSTALL_ROOT")"
    # The temporary directory may be on another filesystem, from which a move
    # is a copy that can fail part way.  So the new tree is completed beside
    # the install first, and the two renames that follow replace it whole.
    incoming="$(mktemp -d "${INSTALL_ROOT}.new.XXXXXX")" && mv "${tmp}/stage" "${incoming}/tree" \
        || die "could not write the new install beside ${INSTALL_ROOT}, so it is unchanged."
    # The compiler needs only the C library of this system; `cryo` needs its
    # OpenSSL too, which install-dependencies.sh sees to.
    "${incoming}/tree/bin/cryoc" --version >/dev/null 2>&1 \
        || die "the new cryoc does not start on this machine, so ${INSTALL_ROOT} is unchanged. It needs glibc 2.34 or newer, and the archive for this processor ($(uname -m))."
    prod_restore
    rm -rf "${INSTALL_ROOT}.old"
    if [ -e "$INSTALL_ROOT" ]; then
        mv -T "$INSTALL_ROOT" "${INSTALL_ROOT}.old" \
            || die "could not move ${INSTALL_ROOT} aside, so it is unchanged."
    fi
    mv -T "${incoming}/tree" "$INSTALL_ROOT" \
        || die "could not put the new install at ${INSTALL_ROOT}, so what was there before stays."
    rm -rf "${INSTALL_ROOT}.old"
    log_ok "installed to ${INSTALL_ROOT}"

    [ $UPGRADE -eq 1 ] || prod_add_path "${INSTALL_ROOT}/bin"

    local linked=1 dependency_arguments=()
    [ $ASSUME_YES -eq 1 ] && dependency_arguments=(--yes)
    "${INSTALL_ROOT}/install-dependencies.sh" "${dependency_arguments[@]}" || linked=0

    echo
    if [ $linked -eq 1 ]; then
        echo "${GREEN}${BOLD}Done.${RESET}  cryo ${ver} is installed and links programs."
    else
        log_warn "cryo ${ver} is installed, but cannot link programs until this succeeds:"
        log_warn "  ${INSTALL_ROOT}/install-dependencies.sh"
    fi
    if [ $UPGRADE -eq 1 ]; then [ $linked -eq 1 ]; return; fi
    echo
    # `cryo` does not start where OpenSSL is missing, which is reported above.
    "${INSTALL_ROOT}/bin/cryo" --version 2>/dev/null | sed 's/^/  /' || true
    echo "  open a new shell (or source your rc) to put cryo on PATH"
    echo "  which install runs:  cryo version --verbose"
    echo "  uninstall:           curl -fsSL https://cryolang.org/install.sh | bash -s -- --uninstall"
    echo
    echo "${TEAL}${BOLD}https://github.com/${REPO_SLUG}${RESET}"
    [ $linked -eq 1 ]
}

# The archives an install builds on demand live in the user's cache, below
# the directory the compiler's cache root names.
prod_cache_archives() {
    if [ -n "${CRYO_HOME:-}" ]; then echo "${CRYO_HOME}/cache/archives"
    elif [ -n "${XDG_CACHE_HOME:-}" ]; then echo "${XDG_CACHE_HOME}/cryo/archives"
    else echo "${HOME}/.cache/cryo/archives"
    fi
}

# The installer replaces and removes whole directories, so it touches only
# one that holds nothing of anyone else's: none there, an empty directory, or
# a Cryo install (its VERSION and bin/cryo).  A prefix naming a directory with
# other files in it is refused before anything is changed.
prod_refuse_foreign() {
    local directory="$1"
    [ -e "$directory" ] || return 0
    if [ -d "$directory" ]; then
        [ -z "$(ls -A "$directory")" ] && return 0
        [ -f "${directory}/VERSION" ] && [ -f "${directory}/bin/cryo" ] && return 0
    fi
    die "${directory} is not a Cryo install (it has no VERSION and bin/cryo), so the installer will not replace or remove it. Name a new or empty directory with --prefix=<dir>, or the directory Cryo is installed in."
}

prod_uninstall() {
    prod_refuse_foreign "$INSTALL_ROOT"
    if [ -e "$INSTALL_ROOT" ]; then
        rm -rf "$INSTALL_ROOT"
        log_ok "removed ${INSTALL_ROOT}"
    else
        log_info "nothing to remove at ${INSTALL_ROOT}"
    fi
    local archives
    archives="$(prod_cache_archives)"
    if [ -e "$archives" ]; then
        rm -rf "$archives"
        log_ok "removed ${archives}"
    fi
    [ $MODIFY_PATH -eq 1 ] || return 0
    # Strip the managed PATH block from common rc files.
    local rc
    for rc in "$HOME/.bashrc" "$HOME/.zshrc" "$HOME/.profile"; do
        [ -f "$rc" ] || continue
        if grep -qF "# >>> cryo install (managed) >>>" "$rc"; then
            sed -i '/# >>> cryo install (managed) >>>/,/# <<< cryo install (managed) <<</d' "$rc"
            log_ok "removed PATH block from ${rc/#$HOME/\~}"
        fi
    done
}

# ============================================================================
# DEV MODE - the programs this checkout built, and a symlink to its stdlib
# ============================================================================
dev_run() {
    [ -z "$PREFIX" ] && PREFIX="/usr/local"

    local SCRIPT_PATH REPO_ROOT SRC_BIN SRC_COMPILER SRC_STDLIB SRC_LSP
    SCRIPT_PATH="$(readlink -f "$0")"
    REPO_ROOT="$(dirname "$SCRIPT_PATH")"
    SRC_BIN="${REPO_ROOT}/compiler/build/cryo"
    SRC_COMPILER="${REPO_ROOT}/compiler/build/cryoc"
    SRC_STDLIB="${REPO_ROOT}/stdlib"
    SRC_LSP=""
    if [ -x "${REPO_ROOT}/bin/cryolsp" ]; then
        SRC_LSP="${REPO_ROOT}/bin/cryolsp"
    elif [ -x "${REPO_ROOT}/tools/CryoLSP/build/cryolsp" ]; then
        SRC_LSP="${REPO_ROOT}/tools/CryoLSP/build/cryolsp"
    fi
    [ -f "${REPO_ROOT}/Makefile" ] || die "could not find Makefile at ${REPO_ROOT} - run --dev from a cloned repo (install.sh next to the Makefile)."

    local DEST_BIN DEST_COMPILER DEST_LSP DEST_SHARE DEST_STDLIB
    DEST_BIN="${PREFIX}/bin/cryo"
    DEST_COMPILER="${PREFIX}/bin/cryoc"
    DEST_LSP="${PREFIX}/bin/cryolsp"
    DEST_SHARE="${PREFIX}/share/cryo"
    DEST_STDLIB="${DEST_SHARE}/stdlib"

    need_sudo_for() {
        local target_dir; target_dir="$(dirname "$1")"
        if [ -w "$target_dir" ] || [ -w "$1" ]; then return 1; fi
        if [ -e "$target_dir" ]; then return 0; fi
        local cur="$target_dir"
        while [ ! -e "$cur" ]; do cur="$(dirname "$cur")"; done
        if [ -w "$cur" ]; then return 1; fi
        return 0
    }
    local USE_SUDO=0
    run() { if [ $USE_SUDO -eq 1 ]; then sudo "$@"; else "$@"; fi; }

    if [ "$ACTION" = "install" ]; then
        [ -x "$SRC_BIN" ] && [ -x "$SRC_COMPILER" ] || die "$SRC_BIN and $SRC_COMPILER are not built - run \`make cryo\` first."
        [ -x "${REPO_ROOT}/lib/lld/ld.lld" ] || die "${REPO_ROOT}/lib/lld/ld.lld, which links every program, is not built - run \`make cryo\` first."
        [ -f "$SRC_STDLIB/lib.cryo" ] || die "$SRC_STDLIB/lib.cryo not found - is the stdlib in place?"
        echo "Dev install (the programs copied, the rest symlinked):"
        echo "  ${DEST_BIN} from ${SRC_BIN}"
        echo "  ${DEST_COMPILER} from ${SRC_COMPILER}"
        [ $INSTALL_LSP -eq 1 ] && [ -n "$SRC_LSP" ] && echo "  ${DEST_LSP} → ${SRC_LSP}"
        echo "  ${DEST_STDLIB} → ${SRC_STDLIB}"
        echo "  Prefix: ${PREFIX}"
        echo
    else
        echo "Dev uninstall: remove the programs and symlinks under ${PREFIX}"
        echo
    fi

    if [ $ASSUME_YES -ne 1 ] && [ -t 0 ]; then
        read -r -p "Continue? [y/N] " reply
        case "$reply" in y|Y|yes|YES) ;; *) die "cancelled" ;; esac
    fi

    if need_sudo_for "$DEST_BIN" || need_sudo_for "$DEST_STDLIB"; then
        USE_SUDO=1
        log_info "prefix '${PREFIX}' is not writable; using sudo."
        command -v sudo >/dev/null 2>&1 || die "sudo not found and prefix not writable - try --prefix=\$HOME/.local."
    fi

    if [ "$ACTION" = "install" ]; then
        run mkdir -p "$(dirname "$DEST_BIN")" "$DEST_SHARE"
        # Removed first: the one there may be a symlink, or running.
        run rm -f "$DEST_BIN" "$DEST_COMPILER"
        run cp "$SRC_BIN" "$DEST_BIN"
        log_ok "copied: ${DEST_BIN}"
        run cp "$SRC_COMPILER" "$DEST_COMPILER"
        log_ok "copied: ${DEST_COMPILER}"
        if [ $INSTALL_LSP -eq 1 ] && [ -n "$SRC_LSP" ]; then
            run ln -sfn "$SRC_LSP" "$DEST_LSP"; log_ok "linked: ${DEST_LSP}"
        fi
        run ln -sfn "$SRC_STDLIB" "$DEST_STDLIB"
        log_ok "linked: ${DEST_STDLIB}"
        "$DEST_BIN" --version >/dev/null 2>&1 && log_ok "cryo --version: $("$DEST_BIN" --version)" || log_warn "binary in place but --version failed."
        echo
        echo "${GREEN}${BOLD}Done.${RESET}  (dev install)"
        command -v cryo >/dev/null 2>&1 || log_warn "add to PATH: export PATH=\"$(dirname "$DEST_BIN"):\$PATH\""
    else
        for p in "$DEST_BIN" "$DEST_COMPILER" "$DEST_LSP" "$DEST_STDLIB"; do
            { [ -L "$p" ] || [ -e "$p" ]; } && run rm -f "$p" && log_ok "removed: ${p}"
        done
        [ -d "$DEST_SHARE" ] && [ -z "$(ls -A "$DEST_SHARE" 2>/dev/null || true)" ] && run rmdir "$DEST_SHARE"
        echo; echo "${GREEN}${BOLD}Done.${RESET}  (dev uninstall)"
    fi
}

# ============================================================================
# Dispatch
# ============================================================================
[ $UPGRADE -eq 1 ] || print_banner

if [ "$MODE" = "dev" ]; then
    dev_run
else
    INSTALL_ROOT="${PREFIX:-$HOME/.cryo}"
    # What is put beside the install is named after it.
    while [ "${INSTALL_ROOT%/}" != "$INSTALL_ROOT" ]; do INSTALL_ROOT="${INSTALL_ROOT%/}"; done
    [ -n "$INSTALL_ROOT" ] || die "/ is the whole file system. Name a directory with --prefix=<dir>."
    case "$ACTION" in
        install)   prod_install ;;
        uninstall) prod_uninstall ;;
    esac
fi

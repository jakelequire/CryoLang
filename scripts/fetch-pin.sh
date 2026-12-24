#!/bin/sh
#
# fetch-pin - put in place the pinned program a sidecar names.
#
#   scripts/fetch-pin.sh bin/cryo            # or bin/cryoc, bin/cryo.exe, bin/cryoc.exe
#   scripts/fetch-pin.sh --asset bin/cryo    # print the pin's release asset name
#
# A pin's sidecar (`<pin>.pin.txt`, written by `make pin`) is the manifest:
# its `sha256` names the pin.  A pin is published as an asset of the
# repository's `pins` release, `<program>-pin-<first 16 hex of the
# sha256>-<os>`, the program `cryo` (the tool) or `cryoc` (the compiler).
# The pin is taken from, in order:
#
#   1. the pin already in place, when its sha256 is the sidecar's;
#   2. the cache, `$CRYO_PIN_CACHE` (default `$XDG_CACHE_HOME/cryo/pins`,
#      or `~/.cache/cryo/pins`), where every pin seen is kept under its
#      sha256 - so a checkout bootstraps offline with any pin it has had;
#   3. the release asset, under `$CRYO_PIN_URL` (default the `pins`
#      release's download URL), kept in the cache once its sha256 matches.
#
# Exit: 0 when the pin is in place; 1 when no source has it.

set -eu

asset_only=0
if [ "${1:-}" = --asset ]; then asset_only=1; shift; fi
[ "$#" -eq 1 ] || { echo "usage: fetch-pin.sh [--asset] <pin>" >&2; exit 2; }
pin="$1"
sidecar="${pin}.pin.txt"
[ -f "$sidecar" ] || { echo "error: ${sidecar} does not exist: no pin is named for ${pin}" >&2; exit 1; }

want="$(sed -n 's/^sha256:[[:space:]]*\([0-9a-f]\{64\}\).*/\1/p' "$sidecar")"
[ -n "$want" ] || { echo "error: ${sidecar} names no sha256" >&2; exit 1; }
case "$pin" in
    *.exe) platform=windows-x86_64.exe ;;
    *)     platform=linux-x86_64 ;;
esac
program="$(basename "$pin" .exe)"
asset="${program}-pin-$(printf '%s' "$want" | cut -c1-16)-${platform}"
if [ "$asset_only" = 1 ]; then echo "$asset"; exit 0; fi

digest() { sha256sum "$1" | cut -d' ' -f1; }

cache="${CRYO_PIN_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/cryo/pins}"
cached="${cache}/${want}"
mkdir -p "$cache"

if [ -f "$pin" ] && [ "$(digest "$pin")" = "$want" ]; then
    [ -f "$cached" ] || cp "$pin" "$cached"
    # Newer than its sidecar, so make takes it as made.
    touch "$pin"
    exit 0
fi

if ! { [ -f "$cached" ] && [ "$(digest "$cached")" = "$want" ]; }; then
    url="${CRYO_PIN_URL:-https://github.com/jakelequire/CryoLang/releases/download/pins}/${asset}"
    command -v curl >/dev/null 2>&1 \
        || { echo "error: no ${pin} matching ${sidecar} is in the cache ${cache}, and curl is not installed to fetch ${url}" >&2; exit 1; }
    echo "==> fetching ${pin} from ${url}"
    rm -f "${cached}.part"
    if ! curl -fsSL --retry 3 --retry-all-errors -o "${cached}.part" "$url"; then
        rm -f "${cached}.part"
        echo "error: no ${pin} matching ${sidecar} is in place or in the cache ${cache}, and ${url} could not be fetched" >&2
        exit 1
    fi
    if [ "$(digest "${cached}.part")" != "$want" ]; then
        rm -f "${cached}.part"
        echo "error: ${url} is not the pin ${sidecar} names: its sha256 differs" >&2
        exit 1
    fi
    mv "${cached}.part" "$cached"
fi

cp "$cached" "$pin"
chmod +x "$pin"
echo "==> ${pin} is the pin ${sidecar} names"

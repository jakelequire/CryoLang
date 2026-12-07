#!/usr/bin/env bash
#
# relink-capture - the link driver the static Linux release is linked
# through (`CRYO_CC`), to record what relinking it against another glibc
# needs.
#
#   CRYO_RELINK_DRIVER   the real C driver every call is passed on to
#   CRYO_RELINK_KIT      the directory the capture is written to
#
# Every call runs the real driver with its arguments unchanged.  A link -
# a call naming an `@<objects>` response file - is first linked partially
# (`-r`) into `$CRYO_RELINK_KIT/<name>.o`, from every input of the link
# except the C library, and the C library's part of the link line is
# written to `$CRYO_RELINK_KIT/<name>.libs`.  Linking `<name>.o` with
# `-static` and those libraries makes the program again: the partial link
# takes from each archive the members the full link takes, and leaves only
# the C library's symbols undefined.

set -euo pipefail

driver="${CRYO_RELINK_DRIVER:?CRYO_RELINK_DRIVER names the real C driver}"
kit="${CRYO_RELINK_KIT:?CRYO_RELINK_KIT names the capture directory}"

arguments=("$@")
output="" link=0
partial=() libc=()
for ((index = 0; index < ${#arguments[@]}; index++)); do
    argument="${arguments[$index]}"
    case "$argument" in
        -o) index=$((index + 1)); output="${arguments[$index]}" ;;
        @*) link=1; partial+=("$argument") ;;
        # The static-link switches name the full link's mode, which `-r`
        # replaces; the relink line passes `-static` itself.
        -static|-static-libstdc++|-static-libgcc) ;;
        -lc|-lm|-lrt|-ldl|-lpthread|-lutil|-lresolv|-lanl|-lcrypt) libc+=("$argument") ;;
        *) partial+=("$argument") ;;
    esac
done

if [ "$link" = 1 ]; then
    [ -n "$output" ] || { echo "relink-capture: a link with no -o" >&2; exit 1; }
    name="$(basename "$output")"
    mkdir -p "$kit"
    # `-Bstatic` makes each `-l` the archive, as the full link's `-static`
    # does; `-no-pie` because a static program is not position-independent.
    "$driver" -r -nostdlib -no-pie -o "${kit}/${name}.o" -Wl,-Bstatic "${partial[@]}"
    printf '%s\n' "${libc[*]}" > "${kit}/${name}.libs"
fi
exec "$driver" "${arguments[@]}"

#!/usr/bin/bash
# Boot a kernel ONCE with changed kernel arguments, without typing them in GRUB.
#
# Makes a copy of the kernel's boot entry with the arguments changed, called
# "Test: ...", and tells GRUB to start that copy on the next boot only. If the
# test boot hangs, hold the power button: the boot after that is the normal
# entry again, with nothing changed.
#
#   sudo tools/boot-test.sh [--kernel VERSION] [--add ARG]... [--remove ARG]...
#   sudo tools/boot-test.sh --clk-keep CLOCK[,CLOCK...]   (preset, see below)
#   sudo tools/boot-test.sh --clean                        (delete test entries)
#
# --clk-keep removes clk_ignore_unused and rhgb (keeping quiet), and adds
# clk_keep_unused=<clocks> and clk_unused_debug=300 (each clock's name on
# screen before it is switched off), for finding the clocks the firmware
# needs (kernel -44 or later).
#
# Then reboot (sudo reboot). The test entry stays in the GRUB menu (at the
# bottom) until --clean or the next test, but is never the default.

set -euo pipefail

ENTRIES=/boot/loader/entries
kver="$(uname -r)"
add=() remove=() clean=0

die() { echo "boot-test: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --kernel) kver="$2"; shift 2 ;;
        --add) add+=("$2"); shift 2 ;;
        --remove) remove+=("$2"); shift 2 ;;
        --clk-keep)
            # Keep "quiet": without it the framebuffer console falls many
            # seconds behind the kernel log, and a freeze at ~1 s happens
            # before it has drawn anything. The clock names are printed at
            # emergency level, which "quiet" still shows.
            remove+=(clk_ignore_unused rhgb ignore_loglevel)
            add+=("clk_keep_unused=$2" clk_unused_debug=300)
            shift 2 ;;
        --clean) clean=1; shift ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
        *) die "unknown option '$1' (see --help)" ;;
    esac
done

[ "$(id -u)" -eq 0 ] || die "run with sudo"

shopt -s nullglob
old=("$ENTRIES"/spxtest-*.conf)
if [ ${#old[@]} -gt 0 ]; then
    rm -f "${old[@]}"
    echo "Removed old test entries: ${old[*]##*/}"
fi
if [ "$clean" -eq 1 ]; then
    grub2-editenv - unset next_entry 2>/dev/null || :
    exit 0
fi

[ ${#add[@]} -gt 0 ] || [ ${#remove[@]} -gt 0 ] || die "nothing to change (use --add, --remove or --clk-keep)"

src=("$ENTRIES"/*-"$kver".conf)
[ ${#src[@]} -eq 1 ] || die "expected one boot entry for $kver in $ENTRIES, found ${#src[@]}"
src="${src[0]}"

grep -q next_entry /boot/grub2/grub.cfg 2>/dev/null || \
    die "/boot/grub2/grub.cfg doesn't use next_entry, so a one-time boot isn't possible"

# New options line: drop the removed arguments, then append the added ones
# (replacing an argument with the same name, like clk_keep_unused=).
opts="$(awk '$1 == "options" { $1 = ""; sub(/^ /, ""); print; exit }' "$src")"
new=""
for a in $opts; do
    keep=1
    for r in "${remove[@]}"; do [ "$a" = "$r" ] && keep=0; done
    for x in "${add[@]}"; do [ "${a%%=*}" = "${x%%=*}" ] && keep=0; done
    [ "$keep" -eq 1 ] && new="$new $a"
done
for x in "${add[@]}"; do new="$new $x"; done
new="${new# }"

id="spxtest-$kver"
dst="$ENTRIES/$id.conf"
# version 0 sorts the entry last, so it never becomes the default by being
# first in the menu.
awk -v opts="$new" -v kver="$kver" '
    $1 == "title"   { print "title Test: " kver; next }
    $1 == "version" { print "version 0"; next }
    $1 == "options" { print "options " opts; next }
    $1 == "id"      { next }
    { print }
' "$src" > "$dst"
chmod 0600 "$dst"
command -v restorecon >/dev/null && restorecon "$dst" 2>/dev/null || :

grub2-reboot "$id"

echo "Test entry: $dst"
echo "Kernel arguments for the next boot only:"
echo "  $new"
echo
echo "Default entry stays: $(grubby --default-title 2>/dev/null || echo '?')"
echo "GRUB environment:"
grub2-editenv list | sed 's/^/  /'
echo
echo "Reboot when ready: sudo reboot"

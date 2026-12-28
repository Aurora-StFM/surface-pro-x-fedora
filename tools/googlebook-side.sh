#!/usr/bin/bash
# Put Googlebook OS (github.com/lhf1a/googlebookos_surface_pro_x) on the
# internal SSD next to Fedora, temporarily, and take it off again.
#
# Googlebook OS ships an 8 GiB disk image with five GPT partitions: super,
# metadata, misc, SQ2PROBE (its EFI partition, with its own GRUB) and
# userdata. Its system finds them by name, and on first boot it grows
# userdata up to the next partition or the end of the disk. This script
# copies the five into space taken from the end of Fedora's partition and
# adds a "Googlebook OS" UEFI boot entry for its own GRUB (not in the boot
# order: start it once with efibootmgr --bootnext, or from the Surface's
# UEFI menu). Fedora's GRUB can't start it: it is built without chainloader.
#
#   sudo tools/googlebook-side.sh status
#   sudo tools/googlebook-side.sh shrink  [--size GIB] [--yes]   # make room (default 32 GiB)
#   sudo tools/googlebook-side.sh install IMAGE.img[.gz] [--yes]
#   sudo tools/googlebook-side.sh uefi    [--yes]                # (re)create the UEFI entry
#   sudo tools/googlebook-side.sh next                           # boot it once, on the next restart
#   sudo tools/googlebook-side.sh remove  [--yes]                # delete it, give the space back
#
# Without --yes every step only prints what it would do. Fedora's btrfs is
# shrunk and grown while running; btrfs supports that. Unplug the Googlebook
# OS USB stick before booting the internal copy: both have the same
# partition names and the same EFI partition ID.

set -euo pipefail

DISK="${SPX_DISK:-/dev/nvme0n1}"
ROOT_MNT="${SPX_ROOT:-/}"
GRUB_DIR="${SPX_GRUB_DIR:-/boot/grub2}"
NAMES=(super metadata misc SQ2PROBE userdata)
MARK="# googlebook-side.sh"

action="${1:-}"; [ $# -gt 0 ] && shift
yes=0 size_mib=$((32 * 1024)) image=""
while [ $# -gt 0 ]; do
    case "$1" in
        --yes) yes=1; shift ;;
        --size) size_mib=$(( $2 * 1024 )); shift 2 ;;
        --size-mib) size_mib="$2"; shift 2 ;;   # for testing
        -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
        -*) echo "unknown option $1" >&2; exit 2 ;;
        *) image="$1"; shift ;;
    esac
done

die() { echo "googlebook-side: $*" >&2; exit 1; }
say() { echo "  $*"; }
run() {
    echo "  + $*"
    [ "$yes" -eq 1 ] && "$@"
    return 0
}
[ "$(id -u)" -eq 0 ] || die "run with sudo"
for c in sfdisk partx resizepart btrfs python3 blkid efibootmgr; do command -v "$c" >/dev/null || die "missing $c"; done

part() { case "$DISK" in *[0-9]) echo "${DISK}p$1" ;; *) echo "$DISK$1" ;; esac; }

# The disk's partition table as "number start size type name" lines, plus
# the last usable sector.
table() {
    sfdisk -J "$1" | python3 -c '
import json, sys, re
t = json.load(sys.stdin)["partitiontable"]
print("LASTLBA", t["lastlba"])
for p in t.get("partitions", []):
    n = re.search(r"(\d+)$", p["node"]).group(1)
    name = (p.get("name") or "-").replace(" ", "_")
    attrs = (p.get("attrs") or "-").replace(" ", "_")
    print(n, p["start"], p["size"], p["type"], name, attrs)
'
}
lastlba() { table "$DISK" | awk '$1 == "LASTLBA" { print $2 }'; }
parts() { table "$DISK" | awk '$1 != "LASTLBA"'; }

root_dev="$(findmnt -no SOURCE "$ROOT_MNT" | sed 's/\[.*//')"
[ "$(findmnt -no FSTYPE "$ROOT_MNT")" = btrfs ] || die "$ROOT_MNT is not btrfs"
root_num="${root_dev##*[!0-9]}"
[ "$(part "$root_num")" = "$root_dev" ] || die "root ($root_dev) is not on $DISK"

gb_parts() { parts | awk 'BEGIN { split("super metadata misc SQ2PROBE userdata", w); for (i in w) want[w[i]] = 1 } want[$5] { print }'; }

show_status() {
    echo "Disk $DISK (last usable sector $(lastlba)):"
    parts | while read -r n s z t nm a; do
        printf '  %-3s start %-11s %8.2f GiB  %s\n' "$n" "$s" "$(echo "$z" | awk '{ print $1 / 2097152 }')" "$nm"
    done
    local end; end="$(parts | awk '{ e = $2 + $3 } e > m { m = e } END { print m }')"
    printf '  free at the end: %.2f GiB\n' "$(awk -v l="$(lastlba)" -v e="$end" 'BEGIN { print (l + 1 - e) / 2097152 }')"
    echo "btrfs on $ROOT_MNT:"
    btrfs filesystem usage -b "$ROOT_MNT" | awk '/Device size:|Used:/ { printf "  %s %.2f GiB\n", $1 " " $2, $NF / 1073741824 }' | head -3
    if [ -n "$(gb_parts)" ]; then echo "Googlebook OS partitions:"; gb_parts | awk '{ print "  " $1 " " $5 }'; fi
    [ -f "$GRUB_DIR/custom.cfg" ] && grep -q "$MARK" "$GRUB_DIR/custom.cfg" && echo "Old GRUB entry (doesn't work): $GRUB_DIR/custom.cfg"
    local n; n="$(uefi_num)"; [ -n "$n" ] && echo "UEFI entry: Boot$n \"$LABEL\""
    return 0
}

LABEL="Googlebook OS"
uefi_num() { efibootmgr | sed -n "s/^Boot\([0-9A-Fa-f]\{4\}\)\*\{0,1\} \+$LABEL\s*$/\1/p; s/^Boot\([0-9A-Fa-f]\{4\}\)\*\{0,1\} \+$LABEL\s.*/\1/p" | head -1; }

# A UEFI entry for Googlebook's GRUB on its SQ2PROBE partition. -C creates it
# without putting it in BootOrder, so Fedora stays the default.
make_uefi_entry() {
    local esp_num; esp_num="$(gb_parts | awk '$5 == "SQ2PROBE" { print $1 }')"
    [ -n "$esp_num" ] || die "no SQ2PROBE partition"
    local old; old="$(uefi_num)"
    [ -n "$old" ] && run efibootmgr -q -b "$old" -B
    run efibootmgr -q -C -d "$DISK" -p "$esp_num" -L "$LABEL" -l '\EFI\BOOT\BOOTAA64.EFI'
    if [ "$yes" -eq 1 ]; then
        local n; n="$(uefi_num)"
        [ -n "$n" ] || die "the UEFI entry wasn't created"
        echo "UEFI entry Boot$n \"$LABEL\" (not in the boot order; Fedora stays the default)."
        echo "Boot it once with: sudo tools/googlebook-side.sh next && sudo reboot"
    fi
}

# Earlier versions put a GRUB entry in custom.cfg; Fedora's GRUB can't run it.
drop_grub_entry() {
    if [ -f "$GRUB_DIR/custom.cfg" ] && grep -q "$MARK" "$GRUB_DIR/custom.cfg"; then
        run rm -f "$GRUB_DIR/custom.cfg"
    fi
}

# Resize the root partition to $1 sectors: the table first, then the
# kernel's view (only this partition, so the busy disk needn't be re-read).
set_root_size() {
    local start; start="$(parts | awk -v n="$root_num" '$1 == n { print $2 }')"
    echo "  + sfdisk -N $root_num: start=$start, size=$1"
    if [ "$yes" -eq 1 ]; then
        echo "start=$start, size=$1" | sfdisk --no-reread --no-tell-kernel -q -N "$root_num" "$DISK"
    fi
    run resizepart "$DISK" "$root_num" "$1"
}

btrfs_devsize() { btrfs filesystem show --raw "$ROOT_MNT" | awk '$1 == "devid" { print $4; exit }'; }

case "$action" in
status) show_status ;;

shrink)
    [ -z "$(gb_parts)" ] || die "Googlebook OS partitions already exist"
    last_num="$(parts | sort -k2,2n | tail -1 | awk '{ print $1 }')"
    [ "$last_num" = "$root_num" ] || die "root isn't the last partition"
    read -r start size <<<"$(parts | awk -v n="$root_num" '$1 == n { print $2, $3 }')"
    want=$(( size_mib * 2048 ))
    new=$(( (size - want) / 2048 * 2048 ))
    used="$(btrfs filesystem usage -b "$ROOT_MNT" | awk '$1 == "Used:" { print $2; exit }')"
    newb=$(( new * 512 ))
    echo "Shrinking $root_dev from $((size / 2097152)) GiB to $((new / 2097152)) GiB (btrfs uses $((used / 1073741824)) GiB)."
    [ $(( used + 8 * 1073741824 )) -lt "$newb" ] || die "not enough free space in btrfs"
    devid="$(btrfs filesystem show --raw "$ROOT_MNT" | awk '$1 == "devid" { print $2; exit }')"
    # btrfs first, 1 GiB below the new partition end, then the partition,
    # then btrfs back up to fill it exactly.
    run btrfs filesystem resize "$devid:$(( newb - 1073741824 ))" "$ROOT_MNT"
    if [ "$yes" -eq 1 ]; then
        [ "$(btrfs_devsize)" -le "$newb" ] || die "btrfs is still bigger than the new partition; stopping"
    fi
    set_root_size "$new"
    run btrfs filesystem resize "$devid:max" "$ROOT_MNT"
    [ "$yes" -eq 1 ] && { echo; show_status; } || echo "Dry run. Add --yes to do it."
    ;;

install)
    [ -n "$image" ] && [ -f "$image" ] || die "give the image file (.img or .img.gz)"
    [ -z "$(gb_parts)" ] || die "Googlebook OS partitions already exist"
    tmp=""
    if [[ "$image" == *.gz ]]; then
        tmp="/var/tmp/googlebook-side.img"
        echo "Decompressing $image to $tmp (8 GiB)..."
        if [ "$yes" -eq 1 ]; then gzip -dc "$image" > "$tmp"; image="$tmp"; else echo "  (dry run: reading the layout from the compressed image needs --yes)"; exit 0; fi
    fi
    loop="$(losetup -rPf --show "$image")"
    trap 'losetup -d "$loop" 2>/dev/null || :; [ -n "$tmp" ] && rm -f "$tmp"' EXIT
    udevadm settle 2>/dev/null || sleep 1
    mapfile -t img < <(table "$loop" | awk '$1 != "LASTLBA"' | sort -k2,2n)
    [ "${#img[@]}" -eq 5 ] || die "the image has ${#img[@]} partitions, expected 5"
    for i in 0 1 2 3 4; do
        [ "$(echo "${img[$i]}" | awk '{ print $5 }')" = "${NAMES[$i]}" ] || die "image partition $((i + 1)) isn't ${NAMES[$i]}"
    done
    end="$(parts | awk '{ e = $2 + $3 } e > m { m = e } END { print m }')"
    free=$(( $(lastlba) + 1 - end ))
    need="$(printf '%s\n' "${img[@]}" | awk '$5 != "userdata" { s += $3 } $5 == "userdata" { s += $3 } END { print s }')"
    echo "Free at the end of $DISK: $((free / 2097152)) GiB; the image needs $((need / 2097152)) GiB (userdata gets the rest)."
    [ "$free" -gt "$need" ] || die "not enough free space; run shrink first"
    first_new=$(( $(parts | awk '{ print $1 }' | sort -n | tail -1) + 1 ))
    script=""
    for i in 0 1 2 3 4; do
        read -r _ _ z t nm a <<<"${img[$i]}"
        line="type=$t, name=$nm"
        [ "$a" != "-" ] && line="$line, attrs=\"${a//_/ }\""
        [ "$nm" != userdata ] && line="size=$z, $line"
        script+="$line"$'\n'
    done
    echo "New partitions $first_new-$((first_new + 4)) on $DISK:"
    printf '%s' "$script" | sed 's/^/    /'
    if [ "$yes" -eq 1 ]; then
        printf '%s' "$script" | sfdisk --no-reread --no-tell-kernel -q --append "$DISK"
        partx -a -n "$first_new:$((first_new + 4))" "$DISK"
        udevadm settle 2>/dev/null || sleep 2
    fi
    for i in 0 1 2 3 4; do
        src="${loop}p$((i + 1))"
        dst="$(part $((first_new + i)))"
        run dd if="$src" of="$dst" bs=4M conv=fsync status=progress
        if [ "$yes" -eq 1 ]; then
            cmp -n "$(blockdev --getsize64 "$src")" "$src" "$dst" || die "$dst doesn't match the image"
            say "$dst (${NAMES[$i]}) verified"
        fi
    done
    echo
    make_uefi_entry
    if [ "$yes" -eq 1 ]; then
        echo
        show_status
        echo
        echo "Done. Unplug the Googlebook OS USB stick first: it has the same partition names."
    else
        echo "Dry run. Add --yes to do it."
    fi
    ;;

uefi)
    [ -n "$(gb_parts)" ] || die "no Googlebook OS partitions on $DISK"
    make_uefi_entry
    drop_grub_entry
    [ "$yes" -eq 1 ] || echo "Dry run. Add --yes to do it."
    ;;

next)
    n="$(uefi_num)"; [ -n "$n" ] || die "no \"$LABEL\" UEFI entry (run: uefi --yes)"
    efibootmgr -q -n "$n"
    echo "The next restart starts Googlebook OS (Boot$n) once; the one after that is Fedora again."
    ;;

remove)
    mapfile -t gb < <(gb_parts | sort -k2,2n)
    [ "${#gb[@]}" -gt 0 ] || die "no Googlebook OS partitions on $DISK"
    [ "${#gb[@]}" -eq 5 ] || die "found ${#gb[@]} of the 5 Googlebook OS partitions; check by hand"
    nums="$(printf '%s\n' "${gb[@]}" | awk '{ print $1 }' | sort -n | tr '\n' ' ')"
    last_num="$(parts | sort -k2,2n | tail -1 | awk '{ print $1 }')"
    for n in $nums; do
        findmnt -rno TARGET "$(part "$n")" >/dev/null && die "$(part "$n") is mounted"
    done
    rstart="$(parts | awk -v n="$root_num" '$1 == n { print $2 + $3 }')"
    printf '%s\n' "${gb[@]}" | awk -v r="$rstart" '$2 < r { exit 1 }' || die "a Googlebook partition sits before Fedora's"
    echo "Deleting partitions $nums($(printf '%s\n' "${gb[@]}" | awk '{ printf "%s ", $5 }'))"
    first="$(echo $nums | awk '{ print $1 }')"; lastn="$(echo $nums | awk '{ print $NF }')"
    if [ "$yes" -eq 1 ]; then
        # shellcheck disable=SC2086
        sfdisk --no-reread --no-tell-kernel -q --delete "$DISK" $nums
        partx -d -n "$first:$lastn" "$DISK" || :
    else
        echo "  + sfdisk --delete $DISK $nums; partx -d"
    fi
    read -r start size <<<"$(parts | awk -v n="$root_num" '$1 == n { print $2, $3 }')"
    new=$(( ($(lastlba) + 1 - start) / 2048 * 2048 ))
    echo "Growing $root_dev to $((new / 2097152)) GiB."
    set_root_size "$new"
    devid="$(btrfs filesystem show --raw "$ROOT_MNT" | awk '$1 == "devid" { print $2; exit }')"
    run btrfs filesystem resize "$devid:max" "$ROOT_MNT"
    drop_grub_entry
    n="$(uefi_num)"; [ -n "$n" ] && run efibootmgr -q -b "$n" -B
    [ "$yes" -eq 1 ] && { echo; show_status; } || echo "Dry run. Add --yes to do it."
    ;;

*) sed -n '2,25p' "$0"; exit 2 ;;
esac

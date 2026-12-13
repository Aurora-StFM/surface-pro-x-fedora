#!/bin/bash
# Find out what KDE's power profiles (power-saver / balanced / performance)
# change on the Surface Pro X.
#
#   tools/power-profile-check.sh     writes ~/power-profiles-<date>.txt
#
# KDE's switch talks to power-profiles-daemon, or on newer Fedora to tuned-ppd,
# which provides the same interface on top of tuned. Those daemons change
# the CPU's energy/performance preference (Intel and AMD only), the
# firmware's platform profile (ACPI laptops), or tuned's settings. This
# script records the CPU frequency policies, the GPU and bus frequency
# scaling (devfreq), the platform profile and a few tuned-related settings
# under each profile, and shows the differences. It also reads the
# performance mode the Surface's embedded controller (SAM) reports, which
# Windows sets with its power slider. At the end it switches back to the
# profile that was active.

set -uo pipefail

# The power profiles D-Bus interface, as KDE uses it. power-profiles-daemon
# and tuned-ppd both provide it; powerprofilesctl only comes with the former.
PPD=(net.hadess.PowerProfiles /net/hadess/PowerProfiles net.hadess.PowerProfiles)
get_profile() {
    busctl get-property "${PPD[@]}" ActiveProfile 2>/dev/null | sed 's/^s "\(.*\)"$/\1/'
}
set_profile() {
    busctl set-property "${PPD[@]}" ActiveProfile s "$1"
}

OUT=~/power-profiles-$(date +%Y%m%d-%H%M).txt
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

snapshot() {
    echo "-- cpufreq"
    for p in /sys/devices/system/cpu/cpufreq/policy*; do
        printf '%s: cpus=%s governor=%s min=%s max=%s cur=%s hw_max=%s' \
            "${p##*/}" "$(cat "$p/related_cpus")" "$(cat "$p/scaling_governor")" \
            "$(cat "$p/scaling_min_freq")" "$(cat "$p/scaling_max_freq")" \
            "$(cat "$p/scaling_cur_freq")" "$(cat "$p/cpuinfo_max_freq")"
        [ -r "$p/energy_performance_preference" ] &&
            printf ' epp=%s' "$(cat "$p/energy_performance_preference")"
        echo
    done
    echo "-- devfreq"
    for d in /sys/class/devfreq/*; do
        [ -e "$d" ] || continue
        printf '%s (%s): governor=%s min=%s max=%s cur=%s\n' "${d##*/}" \
            "$(basename "$(readlink -f "$d/device")")" "$(cat "$d/governor")" \
            "$(cat "$d/min_freq")" "$(cat "$d/max_freq")" "$(cat "$d/cur_freq")"
    done
    echo "-- platform profile"
    cat /sys/firmware/acpi/platform_profile 2>/dev/null || echo "(none)"
    echo "-- other"
    echo "tuned: $(tuned-adm active 2>/dev/null | head -1)"
    for s in vm.dirty_writeback_centisecs vm.laptop_mode kernel.nmi_watchdog; do
        echo "$s = $(sysctl -n $s 2>/dev/null)"
    done
    echo "usb autosuspend: $(cat /sys/module/usbcore/parameters/autosuspend 2>/dev/null)"
    echo "pcie aspm: $(cat /sys/module/pcie_aspm/parameters/policy 2>/dev/null)"
}

ec_profile() {
    # SAM performance mode: TMP category (0x03), target 0x01, instance 0x00,
    # command 0x02 (get), as in linux-surface's surface_platform_profile.
    # 1 normal, 2 battery saver, 3 better performance, 4 best performance.
    sudo modprobe surface_aggregator_cdev
    sudo python3 - <<'PY'
import ctypes, fcntl, os, struct
def ioc(d, nr, size): return (d << 30) | (size << 16) | (0xA5 << 8) | nr
REQUEST = ioc(3, 1, 40)
try:
    fd = os.open("/dev/surface/aggregator", os.O_RDWR)
except OSError as e:
    print(f"can't open /dev/surface/aggregator: {e}"); raise SystemExit
rsp = ctypes.create_string_buffer(64)
req = bytearray(struct.pack("<BBBBHhQH6xQH6x", 0x03, 0x01, 0x02, 0x00,
                            1, 0,                       # flags: has response
                            0, 0,                       # no payload
                            ctypes.addressof(rsp), len(rsp.raw)))
fcntl.ioctl(fd, REQUEST, req, True)
status = struct.unpack_from("<h", req, 6)[0]
length = struct.unpack_from("<H", req, 32)[0]
names = {1: "normal", 2: "battery saver", 3: "better performance", 4: "best performance"}
if status:
    print(f"request failed: status {status}")
elif length >= 4:
    prof = struct.unpack_from("<I", rsp.raw)[0]
    print(f"EC performance mode: {prof} ({names.get(prof, 'unknown')}), raw {rsp.raw[:length].hex()}")
else:
    print(f"unexpected response length {length}: {rsp.raw[:length].hex()}")
PY
}

{
echo "== $(date)  kernel $(uname -r)"
echo "== daemon"
rpm -q power-profiles-daemon tuned tuned-ppd 2>&1
for s in power-profiles-daemon tuned tuned-ppd; do
    printf '%s: %s\n' "$s" "$(systemctl is-active $s 2>/dev/null)"
done
echo "== power profiles (D-Bus)"
echo "active: $(get_profile)"
busctl get-property "${PPD[@]}" Profiles 2>&1
echo "== tuned-ppd profile mapping"
cat /etc/tuned/ppd.conf 2>&1
echo "== available cpufreq governors"
cat /sys/devices/system/cpu/cpufreq/policy0/scaling_available_governors
echo "== EC"
ec_profile
} > "$OUT" 2>&1

orig=$(get_profile)
for prof in power-saver balanced performance; do
    if set_profile "$prof" 2>>"$OUT"; then
        sleep 3
        snapshot > "$TMP/$prof"
    else
        echo "could not switch to $prof" > "$TMP/$prof"
    fi
done
[ -n "$orig" ] && set_profile "$orig"

{
echo
echo "== balanced"
cat "$TMP/balanced"
for prof in power-saver performance; do
    echo
    echo "== $prof: differences from balanced (cur= values change all the time)"
    d=$(diff "$TMP/balanced" "$TMP/$prof" | grep '^[<>]')
    echo "${d:-(no differences)}"
done
} >> "$OUT"

echo "Wrote $OUT (profile restored to: ${orig:-unknown})"

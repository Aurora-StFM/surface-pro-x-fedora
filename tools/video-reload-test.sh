#!/bin/bash
# Test whether the video core's firmware boots a second time: decode, unload
# the driver, load it again, decode again, and print the kernel messages.
#
# On Iris1 (SC8180X) the first firmware boot after power-on works, but so far
# a second one doesn't (TrustZone says it started, the firmware never runs).
#
# Usage: tools/video-reload-test.sh                 (default settings)
#        tools/video-reload-test.sh --no-low-power  (fw_low_power_mode=0: the
#            kernel keeps the codec power domains instead of the firmware)
#
# If the driver is already loaded, that load counts as the first one. Reboot
# between runs: after a failed second boot the core stays unusable.
set -u

cd "$(dirname "$0")/.." || exit 1

opts="sc8180x_experimental=1"
want_lp=Y
if [ "${1:-}" = "--no-low-power" ]; then
    opts="$opts fw_low_power_mode=0"
    want_lp=N
fi

sudo -v || exit 1

load() {
    sudo modprobe venus_core $opts
    echo "   modprobe exit $?"
    sleep 2
}

decode() {
    if ls /dev/video* >/dev/null 2>&1; then
        tools/video-test.sh | grep -E '^== (vp8|h264)|decoded|failed|skipped' | sed 's/^/   /'
    else
        echo "   no /dev/video devices: the driver didn't come up"
    fi
}

if [ -d /sys/module/venus_core ]; then
    lp=$(cat /sys/module/venus_core/parameters/fw_low_power_mode 2>/dev/null || echo "?")
    echo "== driver already loaded (fw_low_power_mode=$lp), using that as the first load"
    if [ "$lp" != "$want_lp" ]; then
        echo "   note: it was loaded with fw_low_power_mode=$lp, this run asks for $want_lp;"
        echo "   reboot and run the script without loading the driver first for a clean test"
    fi
else
    echo "== first load ($opts)"
    load
fi
decode

echo
echo "== unload"
sudo modprobe -r venus_enc venus_dec venus_core
echo "   modprobe -r exit $?"
sleep 1

echo
echo "== second load ($opts)"
load
decode

echo
echo "== kernel messages (this boot)"
journalctl -k -b --no-pager -q | grep -iE 'iris1|venus' | grep -vE '\+0x' | tail -30 | sed 's/^/   /'
echo "   (end)"

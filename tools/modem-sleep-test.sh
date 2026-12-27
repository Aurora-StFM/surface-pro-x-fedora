#!/bin/bash
# Find out whether the modem subsystem keeps the SC8180X's always-on
# subsystem (AOSS) from sleeping.
#
# The AOSS only sleeps when every subsystem is asleep. The WCN3990 Wi-Fi
# firmware runs on the modem subsystem, and its sleep counter has stayed at 0
# since boot. This runs two 2-minute screen-off idle measurements with
# tools/power-states.py:
#
#   A. Wi-Fi radio off (the modem keeps running, with no Wi-Fi work)
#   B. modem processor stopped as well
#
# and prints the sleep counters of each. At the end (also on Ctrl+C) it
# starts the modem again and turns Wi-Fi back on, but the Wi-Fi driver
# (ath10k_snoc) doesn't recover from a modem restart: Wi-Fi only comes back
# after a reboot (Dec 2026). Test A alone (Wi-Fi radio off) is harmless.
#
# Run it from the kit folder, in a terminal in your desktop session (it turns
# the screen off and on with kscreen-doctor), on battery:
#   tools/modem-sleep-test.sh
# The full reports are saved in /tmp/spx-modem-test/.
set -u

cd "$(dirname "$0")/.." || exit 1
OUT=/tmp/spx-modem-test
SECONDS_PER_TEST=120

modem=""
for r in /sys/class/remoteproc/remoteproc*; do
    case "$(cat "$r/name" 2>/dev/null)" in
        modem|*mpss*|*4080000*) modem=$r ;;
    esac
done
if [ -z "$modem" ]; then
    echo "No modem remote processor found. The remote processors are:"
    for r in /sys/class/remoteproc/remoteproc*; do
        echo "  $r: $(cat "$r/name") ($(cat "$r/state"))"
    done
    exit 1
fi

sudo -v || exit 1
mkdir -p "$OUT"

restore() {
    trap - EXIT INT TERM
    kscreen-doctor --dpms on >/dev/null 2>&1
    if [ "$(cat "$modem/state")" != "running" ]; then
        echo "== starting the modem again"
        echo start | sudo tee "$modem/state" >/dev/null
        sleep 5
    fi
    echo "== turning Wi-Fi back on"
    nmcli radio wifi on
    echo "   (if the modem was stopped, Wi-Fi only comes back after a reboot)"
}
trap restore EXIT
trap 'exit 130' INT TERM

measure() {  # $1 = test name, $2 = report file
    echo "   measuring for $SECONDS_PER_TEST s with the screen off;"
    echo "   leave the Surface alone, the screen comes back on by itself"
    sleep 2
    kscreen-doctor --dpms off >/dev/null 2>&1
    sudo tools/power-states.py --idle "$SECONDS_PER_TEST" > "$2" 2>&1
    kscreen-doctor --dpms on >/dev/null 2>&1
    echo "   $1 result:"
    grep -E '^   (aosd|cxsd|ddr|modem|slpi|adsp|cdsp)' "$2" | sed 's/^/  /'
    grep -E '^   used|not on battery' "$2" | sed 's/^/  /'
}

echo "== modem processor: $modem ($(cat "$modem/name"), $(cat "$modem/state"))"
echo "== Wi-Fi power saving: $(iw dev wlan0 get power_save 2>/dev/null || echo unknown)"
echo "== battery: $(cat /sys/class/power_supply/BAT1/status)"
[ "$(cat /sys/class/power_supply/BAT1/status)" = "Discharging" ] || \
    echo "   (unplug the charger for a power figure; the sleep counters work either way)"

echo
echo "== test A: Wi-Fi radio off"
nmcli radio wifi off
sleep 5
measure "test A" "$OUT/a-wifi-off.txt"

echo
echo "== test B: modem processor stopped too (Wi-Fi needs a reboot afterwards)"
echo stop | sudo tee "$modem/state" >/dev/null
sleep 5
echo "   modem state: $(cat "$modem/state")"
measure "test B" "$OUT/b-modem-stopped.txt"

echo
echo "Full reports: $OUT/a-wifi-off.txt and $OUT/b-modem-stopped.txt"

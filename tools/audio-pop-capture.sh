#!/usr/bin/env bash
# Run this WHILE the speakers are popping: it saves the state of every audio
# layer in a few seconds, then stops the audio DSP so the popping ends.
# Without speaker protection, don't let the popping run for long.
#
# Run ON THE SURFACE as your normal user (it uses sudo):
#   ./audio-pop-capture.sh
# Result: ~/audio-pop-<date-time>.tar.gz
# Start audio again afterwards with tools/start-audio.sh.
set -uo pipefail

[ "$(id -u)" -ne 0 ] || { echo "run as your normal user, not with sudo" >&2; exit 1; }
STOP=/usr/libexec/surface-pro-x/surface-pro-x-audio-sleep
OUT="$HOME/audio-pop-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
sudo -v || exit 1

echo "==> Saving the audio state (a few seconds)"
date --iso-8601=seconds > "$OUT/time.txt"
uptime >> "$OUT/time.txt"
uname -r > "$OUT/kernel.txt"

# Kernel: DSP, SLIMbus, SoundWire, codec and amplifier messages.
sudo dmesg -T > "$OUT/dmesg.txt" 2>&1

# Which PCM streams are open, their state (RUNNING, XRUN, ...) and format.
for f in /proc/asound/card*/pcm*/sub*/status /proc/asound/card*/pcm*/sub*/hw_params; do
    [ -e "$f" ] && { echo "--- $f"; cat "$f"; }
done > "$OUT/pcm-status.txt" 2>&1
cat /proc/asound/cards > "$OUT/cards.txt" 2>&1

# PipeWire's view: active nodes, their state and xrun counters.
wpctl status > "$OUT/wpctl-status.txt" 2>&1
pw-top -b -n 2 > "$OUT/pw-top.txt" 2>&1
journalctl --user -b --since "-15min" -u pipewire -u wireplumber -u pipewire-pulse \
    --no-pager > "$OUT/pipewire-journal.txt" 2>&1

# Mixer and the speaker amplifiers' registers, read from the hardware.
amixer -c 0 contents > "$OUT/amixer.txt" 2>&1
DBG=/sys/kernel/debug
sudo mountpoint -q "$DBG" || sudo mount -t debugfs none "$DBG"
for d in $(sudo sh -c "ls -d $DBG/regmap/* 2>/dev/null"); do
    case "$(basename "$d")" in *wsa*|*217*) ;; *) continue ;; esac
    sudo sh -c "[ -e '$d/cache_bypass' ] && echo Y > '$d/cache_bypass'; cat '$d/name' '$d/registers' 2>&1; [ -e '$d/cache_bypass' ] && echo N > '$d/cache_bypass'" \
        > "$OUT/regmap-$(basename "$d" | tr ':/' '__').txt" 2>&1
done

# DSP states, and recent sleep/resume, for timing.
for r in /sys/class/remoteproc/*; do
    echo "$(cat "$r/name" 2>/dev/null): $(cat "$r/state" 2>/dev/null)"
done > "$OUT/remoteproc.txt"
journalctl -b --no-pager -g 'suspend|resume|Sleep|sleep' | tail -20 > "$OUT/sleep-events.txt" 2>&1

echo "==> Stopping the audio DSP"
if [ -x "$STOP" ]; then
    sudo "$STOP" stop > "$OUT/stop.txt" 2>&1
else
    echo "warning: $STOP not found (surface-pro-x-support 1.12 or later needed)" | tee "$OUT/stop.txt"
fi
for r in /sys/class/remoteproc/*; do
    echo "$(cat "$r/name" 2>/dev/null): $(cat "$r/state" 2>/dev/null)"
done > "$OUT/remoteproc-after-stop.txt"
sudo dmesg -T | tail -40 > "$OUT/dmesg-after-stop.txt" 2>&1

tar -czf "$OUT.tar.gz" -C "$(dirname "$OUT")" "$(basename "$OUT")"
echo "==> Done: $OUT.tar.gz"
echo "    Audio is off now; start it again with tools/start-audio.sh."

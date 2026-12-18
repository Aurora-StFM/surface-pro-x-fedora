#!/bin/bash
# Test the built-in microphones without PipeWire or the UCM profile.
#
# Sets the same mixer route as Googlebook OS for the Surface Pro X (where the
# microphones work), records 5 seconds straight from the sound card's capture
# device (MultiMedia2, PCM device 1), and reports whether any sound came in,
# plus the kernel messages from the attempt. PipeWire is stopped for the test
# and started again at the end.
#
# The audio DSP must be running (start audio first). Speak while it records.
#
# Usage: tools/mic-test.sh            (prints a report; send it back)
set -u

card=$(grep -l 'Surface-Pro-X' /proc/asound/card*/id 2>/dev/null | head -1 | sed 's#.*/card\([0-9]*\)/id#\1#')
if [ -z "$card" ]; then
    echo "No Surface-Pro-X sound card: start audio first." >&2
    exit 1
fi

out=/tmp/mic-test.wav
user_units="pipewire.socket pipewire-pulse.socket wireplumber.service pipewire-pulse.service pipewire.service"

restore() {
    systemctl --user start pipewire.socket pipewire-pulse.socket wireplumber.service >/dev/null 2>&1
}
trap restore EXIT

echo "== stopping PipeWire for the test"
systemctl --user stop $user_units >/dev/null 2>&1
sleep 1

set_ctl() { amixer -q -c "$card" cset "name=$1" "$2" || echo "   could not set $1 = $2"; }

echo "== setting the microphone route (card $card)"
set_ctl 'MultiMedia2 Mixer SLIMBUS_0_TX' 1
set_ctl 'AIF1_CAP Mixer SLIM TX0' 1
set_ctl 'AIF1_CAP Mixer SLIM TX1' 1
set_ctl 'CDC_IF TX0 MUX' DEC0
set_ctl 'CDC_IF TX1 MUX' DEC1
set_ctl 'ADC MUX0' DMIC
set_ctl 'ADC MUX1' DMIC
set_ctl 'DMIC MUX0' DMIC0
set_ctl 'DMIC MUX1' DMIC1
set_ctl 'DEC0 Volume' 96
set_ctl 'DEC1 Volume' 96

echo "== route as set"
for c in 'MultiMedia2 Mixer SLIMBUS_0_TX' 'AIF1_CAP Mixer SLIM TX0' 'AIF1_CAP Mixer SLIM TX1' \
         'CDC_IF TX0 MUX' 'CDC_IF TX1 MUX' 'ADC MUX0' 'ADC MUX1' 'DMIC MUX0' 'DMIC MUX1' \
         'DEC0 Volume' 'DEC1 Volume'; do
    printf '   %-32s %s\n' "$c" "$(amixer -c "$card" cget "name=$c" | sed -n 's/.*: values=//p')"
done

mark=$(date '+%Y-%m-%d %H:%M:%S')
echo "== recording 5 seconds from hw:$card,1: speak now"
arecord -D "hw:$card,1" -f S16_LE -r 48000 -c 2 -d 5 "$out" 2>&1 | sed 's/^/   /'

echo "== result"
python3 - "$out" <<'EOF'
import sys, wave, array
try:
    w = wave.open(sys.argv[1])
except Exception as e:
    print("   no recording:", e); sys.exit()
a = array.array('h', w.readframes(w.getnframes()))
left, right = a[0::2], a[1::2]
for name, ch in (("left (DMIC0)", left), ("right (DMIC1)", right)):
    if not ch:
        print("   %s: no samples" % name); continue
    skip = ch[4800:] or ch   # skip the first 0.1 s (start-up click)
    peak = max(map(abs, skip)); zeros = sum(1 for s in skip if s == 0) * 100 // len(skip)
    print("   %s: peak %d of 32767, %d%% exact zeros" % (name, peak, zeros))
EOF

echo "== kernel messages during the test"
journalctl -k --since "$mark" --no-pager -q | grep -iE 'q6|afe|asm|slim|wcd|ngd|apr|audio|snd' | tail -30 | sed 's/^/   /'
echo "   (end)"

echo "== starting PipeWire again"

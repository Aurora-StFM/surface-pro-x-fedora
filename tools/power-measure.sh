#!/bin/bash
# Measure how much power the Surface Pro X's fast CPU cores use at different
# top frequencies, to choose the caps for the power-saver profile.
#
#   tools/power-measure.sh           takes about 10 minutes
#
# Run it on battery (charger unplugged), with the screen on at a fixed
# brightness and other apps closed. It needs sudo to change the frequency
# limit and restores it at the end.
#
# For each cap on the fast cluster (cpu4-7; the efficient cores cpu0-3 keep
# their full range) it runs the same fixed amount of work on the fast cores
# (xz compression, one job per core) and samples the battery's power draw.
# The result per cap: how long the work took, the average power, the energy
# the work cost (power x time), and the hottest temperature reached. Less
# energy for the same work means longer battery life; a longer time means
# the Surface feels slower. An idle measurement first gives the baseline
# (screen and the rest of the system).

set -euo pipefail

POLICY=/sys/devices/system/cpu/cpufreq/policy4
BIG_CPUS=4-7
JOBS=4
TARGET_SECONDS=40      # length of each run at the highest frequency
COOLDOWN=45            # seconds between runs, so each starts equally cool
OUT=~/power-measure-$(date +%Y%m%d-%H%M).txt

battery=
for b in /sys/class/power_supply/*; do
    [ "$(cat "$b/type" 2>/dev/null)" = Battery ] && { battery=$b; break; }
done
[ -n "$battery" ] || { echo "No battery found." >&2; exit 1; }
if [ "$(cat "$battery/status")" != Discharging ]; then
    echo "Unplug the charger first (battery status: $(cat "$battery/status"))." >&2
    exit 1
fi
command -v xz >/dev/null || { echo "xz is missing: sudo dnf install xz" >&2; exit 1; }

# Battery power in milliwatts. The driver reports either power_now (uW) or
# current_now (uA) with voltage_now (uV), depending on the battery's units.
power_mw() {
    if [ -r "$battery/power_now" ]; then
        echo $(( $(cat "$battery/power_now") / 1000 ))
    else
        local i v
        i=$(cat "$battery/current_now"); v=$(cat "$battery/voltage_now")
        echo $(( ${i#-} / 1000 * (v / 1000) / 1000 ))
    fi
}

max_temp() {
    local t max=0
    for z in /sys/class/thermal/thermal_zone*/temp; do
        t=$(cat "$z" 2>/dev/null) || continue
        (( t > max )) && max=$t
    done
    echo $(( max / 1000 ))
}

sudo -v
orig_max=$(cat $POLICY/scaling_max_freq)
WORK=$(mktemp -d)
cleanup() {
    echo "$orig_max" | sudo tee $POLICY/scaling_max_freq >/dev/null
    rm -rf "$WORK"
}
trap cleanup EXIT

set_cap() { echo "$1" | sudo tee $POLICY/scaling_max_freq >/dev/null; }

# Sample power every half second while a command runs; print
# "<seconds> <average mW> <max temp C>".
measure() {
    local samples=$WORK/samples start end
    : > "$samples"
    ( while :; do echo "$(power_mw) $(max_temp)" >> "$samples"; sleep 0.5; done ) &
    local sampler=$!
    start=$(date +%s.%N)
    "$@"
    end=$(date +%s.%N)
    kill $sampler; wait $sampler 2>/dev/null || :
    awk -v s="$start" -v e="$end" \
        '{ p += $1; n++; if ($2 > m) m = $2 } END { printf "%.1f %d %d\n", e - s, p / n, m }' "$samples"
}

# The fixed work: PASSES rounds of one xz job per fast core.
seq 1 2500000 > "$WORK/data"
work() {
    local pass j pids
    for (( pass = 0; pass < PASSES; pass++ )); do
        pids=()
        for (( j = 0; j < JOBS; j++ )); do
            taskset -c $BIG_CPUS xz -6 -T1 -c "$WORK/data" > /dev/null &
            pids+=($!)
        done
        # Only these jobs: a bare "wait" would also wait for the sampler.
        wait "${pids[@]}"
    done
}

# Caps: the highest frequency and about 80%, 65% and 50% of it, rounded to
# frequencies the cluster supports.
read -r -a freqs < $POLICY/scaling_available_frequencies
hw_max=$(cat $POLICY/cpuinfo_max_freq)
caps=()
for pct in 100 80 65 50; do
    want=$(( hw_max * pct / 100 )) best=${freqs[0]}
    for f in "${freqs[@]}"; do (( f <= want && f > best )) && best=$f; done
    [[ " ${caps[*]} " == *" $best "* ]] || caps+=("$best")
done

{
echo "== $(date)  kernel $(uname -r)"
echo "fast cluster frequencies: ${freqs[*]}"
echo "battery: $(cat "$battery/capacity")%, brightness: $(cat /sys/class/backlight/*/brightness 2>/dev/null | head -1)"
} | tee "$OUT"

echo "Measuring idle power for 30 s (don't touch the Surface)..."
sleep 5
read -r _ idle_mw idle_temp < <(measure sleep 30)
echo "idle: ${idle_mw} mW, ${idle_temp} C" | tee -a "$OUT"

# Calibrate the amount of work to about TARGET_SECONDS at full speed.
set_cap "$hw_max"
PASSES=1
read -r one_pass _ _ < <(measure work)
PASSES=$(awk -v t="$TARGET_SECONDS" -v p="$one_pass" 'BEGIN { n = int(t / p + 0.999); print (n < 1 ? 1 : n) }')
echo "work: $PASSES passes of $JOBS xz jobs (one pass took ${one_pass} s)" | tee -a "$OUT"

printf '\n%-10s %8s %9s %10s %10s %7s\n' "cap MHz" "time s" "avg mW" "energy J" "above idle" "max C" | tee -a "$OUT"
for cap in "${caps[@]}"; do
    echo "cooling down ${COOLDOWN} s..." >&2
    sleep $COOLDOWN
    set_cap "$cap"
    read -r t mw temp < <(measure work)
    energy=$(awk -v t="$t" -v p="$mw" 'BEGIN { printf "%d", t * p / 1000 }')
    extra=$(awk -v t="$t" -v p="$mw" -v i="$idle_mw" 'BEGIN { printf "%d", t * (p - i) / 1000 }')
    printf '%-10s %8s %9s %10s %10s %7s\n' $(( cap / 1000 )) "$t" "$mw" "$energy" "$extra" "$temp" | tee -a "$OUT"
done

echo
echo "Wrote $OUT. 'above idle' is the energy the work itself cost."

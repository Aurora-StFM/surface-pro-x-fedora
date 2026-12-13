#!/bin/bash
# Measure what the Surface Pro X's power controls do, to choose the settings
# for the kit's power profiles.
#
#   tools/power-measure.sh            all three tests, about 30 minutes
#   tools/power-measure.sh cpu ec     only the tests named (cpu, ec, gpu)
#
# Run it on battery (charger unplugged), with KDE's power profile on
# Balanced, the screen on at a fixed brightness and other apps closed. Don't
# touch the Surface while it runs. It needs sudo for the frequency limits and
# the EC mode, and puts every setting back at the end.
#
# cpu: fast-core caps. For each cap on the fast cluster (cpu4-7; the
#      efficient cores cpu0-3 keep their full range) it runs the same fixed
#      amount of work on the fast cores (xz compression, one job per core).
#      Per cap: how long the work took, the average power, and the energy it
#      cost (power x time). Less energy for the same work means longer
#      battery life; a longer time means the Surface feels slower.
# ec:  the EC's performance mode (the platform profile: low-power, balanced,
#      performance). In each mode, every core runs xz flat out for a few
#      minutes, long enough for the Surface to heat up and slow down. Per
#      mode: how much work got done, the average power, the fast cores'
#      clock at the start and at the end, how long until they first slowed
#      down, and the hottest temperature. If the modes come out the same,
#      the EC mode doesn't change anything Linux can see.
# gpu: GPU caps. For each cap on the GPU's top clock it renders a glmark2
#      scene off-screen for 30 s. Per cap: frames per second, the average
#      power, and the energy per frame (mJ).
#
# An idle measurement first gives the baseline (screen and the rest of the
# system), and the results are written to ~/power-measure-<date>.txt.

set -euo pipefail

POLICY=/sys/devices/system/cpu/cpufreq/policy4
BIG_CPUS=4-7
JOBS=4
TARGET_SECONDS=40      # cpu: length of each run at the highest frequency
COOLDOWN=45            # cpu, gpu: seconds between runs
EC_SECONDS=150         # ec: length of each flat-out run
EC_MODES="low-power balanced performance"
GPU_SECONDS=30
GPU_SCENE=refract
OUT=~/power-measure-$(date +%Y%m%d-%H%M).txt

tests=("$@")
[ ${#tests[@]} -gt 0 ] || tests=(cpu ec gpu)
for t in "${tests[@]}"; do
    case $t in cpu|ec|gpu) ;; *) echo "Unknown test '$t' (use cpu, ec, gpu)." >&2; exit 1 ;; esac
done
want() { [[ " ${tests[*]} " == *" $1 "* ]]; }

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

profile_dir=
for d in /sys/class/platform-profile/*; do
    [ -e "$d/profile" ] && { profile_dir=$d; break; }
done
if want ec && [ -z "$profile_dir" ]; then
    echo "No platform profile (kernel -18 or newer with surface_platform_profile loaded); skipping the ec test." >&2
    tests=("${tests[@]/ec}")
fi

gpu=
for d in /sys/class/devfreq/*; do
    [[ "$(readlink -f "$d/device")" == *gpu* ]] && { gpu=$d; break; }
done
glmark=
for g in glmark2-es2-wayland glmark2-wayland; do
    command -v $g >/dev/null && { glmark=$g; break; }
done
if want gpu && { [ -z "$gpu" ] || [ -z "$glmark" ]; }; then
    [ -z "$gpu" ] && echo "No GPU frequency scaling found; skipping the gpu test." >&2
    [ -z "$glmark" ] && echo "glmark2 is missing (sudo dnf install glmark2); skipping the gpu test." >&2
    tests=("${tests[@]/gpu}")
fi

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
# Keep sudo's timestamp fresh: the ec test runs longer than it lasts.
( while :; do sudo -n -v 2>/dev/null; sleep 60; done ) &
keepalive=$!

orig_cpu_max=$(cat $POLICY/scaling_max_freq)
orig_gpu_max=$([ -n "$gpu" ] && cat "$gpu/max_freq" || :)
orig_profile=$([ -n "$profile_dir" ] && cat "$profile_dir/profile" || :)
WORK=$(mktemp -d)
cleanup() {
    pkill -f "xz -6 -T1 -c $WORK/data" 2>/dev/null || :
    echo "$orig_cpu_max" | sudo tee $POLICY/scaling_max_freq >/dev/null
    [ -n "$orig_gpu_max" ] && echo "$orig_gpu_max" | sudo tee "$gpu/max_freq" >/dev/null
    [ -n "$orig_profile" ] && echo "$orig_profile" | sudo tee "$profile_dir/profile" >/dev/null
    kill $keepalive 2>/dev/null || :
    rm -rf "$WORK"
}
trap cleanup EXIT

set_cpu_cap() { echo "$1" | sudo tee $POLICY/scaling_max_freq >/dev/null; }
set_gpu_cap() { echo "$1" | sudo tee "$gpu/max_freq" >/dev/null; }

# Sample power, temperature and the fast cores' clock every half second while
# a command runs; print "<seconds> <average mW> <max temp C>". The samples
# stay in $WORK/samples ("<seconds since start> <mW> <C> <kHz>").
measure() {
    local samples=$WORK/samples start end
    : > "$samples"
    start=$(date +%s.%N)
    ( while :; do
          echo "$(awk -v s="$start" -v n="$(date +%s.%N)" 'BEGIN { printf "%.1f", n - s }') $(power_mw) $(max_temp) $(cat $POLICY/scaling_cur_freq)" >> "$samples"
          sleep 0.5
      done ) &
    local sampler=$!
    "$@"
    end=$(date +%s.%N)
    kill $sampler; wait $sampler 2>/dev/null || :
    awk -v s="$start" -v e="$end" \
        '{ p += $2; n++; if ($3 > m) m = $3 } END { printf "%.1f %d %d\n", e - s, p / n, m }' "$samples"
}

# Wait until the Surface has cooled to near its idle temperature (at most
# 4 minutes), so each run starts the same.
cool_down() {
    local waited=0
    sleep "$1"
    while (( $(max_temp) > idle_temp + 3 && waited < 240 )); do
        sleep 10; waited=$(( waited + 10 ))
    done
}

seq 1 2500000 > "$WORK/data"

# cpu: PASSES rounds of one xz job per fast core.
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

# ec: one xz loop per core for EC_SECONDS; each finished job adds a line to
# $WORK/done.
flat_out() {
    local j loops=()
    : > "$WORK/done"
    for (( j = 0; j < $(nproc); j++ )); do
        ( while :; do xz -6 -T1 -c "$WORK/data" > /dev/null && echo >> "$WORK/done"; done ) &
        loops+=($!)
    done
    sleep $EC_SECONDS
    kill "${loops[@]}" 2>/dev/null || :
    pkill -f "xz -6 -T1 -c $WORK/data" 2>/dev/null || :
    wait "${loops[@]}" 2>/dev/null || :
}

# gpu: one glmark2 scene, off-screen, for GPU_SECONDS.
render() {
    $glmark --off-screen -b "$GPU_SCENE:duration=$GPU_SECONDS" > "$WORK/glmark" 2>&1 || :
}

# Frequencies at about 100, 80, 65 and 50% of the highest, picked from a
# list of the ones the hardware supports.
pick_caps() {
    local hw_max=$1; shift
    local pct want best f caps=()
    for pct in 100 80 65 50; do
        want=$(( hw_max * pct / 100 )) best=$(printf '%s\n' "$@" | sort -n | head -1)
        for f in "$@"; do (( f <= want && f > best )) && best=$f; done
        [[ " ${caps[*]} " == *" $best "* ]] || caps+=("$best")
    done
    echo "${caps[@]}"
}

{
echo "== $(date)  kernel $(uname -r)  tests: ${tests[*]}"
echo "tuned: $(tuned-adm active 2>/dev/null | head -1)"
echo "governor: $(cat $POLICY/scaling_governor), EC mode: ${orig_profile:-none}"
echo "fast cluster frequencies: $(cat $POLICY/scaling_available_frequencies)"
[ -n "$gpu" ] && echo "GPU ${gpu##*/} frequencies: $(cat "$gpu/available_frequencies")"
echo "battery: $(cat "$battery/capacity")%, brightness: $(cat /sys/class/backlight/*/brightness 2>/dev/null | head -1)"
} | tee "$OUT"

echo "Measuring idle power for 30 s (don't touch the Surface)..."
sleep 5
read -r _ idle_mw idle_temp < <(measure sleep 30)
echo "idle: ${idle_mw} mW, ${idle_temp} C" | tee -a "$OUT"

if want cpu; then
    read -r -a freqs < $POLICY/scaling_available_frequencies
    hw_max=$(cat $POLICY/cpuinfo_max_freq)
    read -r -a caps < <(pick_caps "$hw_max" "${freqs[@]}")

    # Calibrate the amount of work to about TARGET_SECONDS at full speed.
    set_cpu_cap "$hw_max"
    PASSES=1
    read -r one_pass _ _ < <(measure work)
    PASSES=$(awk -v t="$TARGET_SECONDS" -v p="$one_pass" 'BEGIN { n = int(t / p + 0.999); print (n < 1 ? 1 : n) }')
    echo -e "\n== cpu: fast-core caps, $PASSES passes of $JOBS xz jobs (one pass took ${one_pass} s)" | tee -a "$OUT"

    printf '%-10s %8s %9s %10s %10s %7s\n' "cap MHz" "time s" "avg mW" "energy J" "above idle" "max C" | tee -a "$OUT"
    for cap in "${caps[@]}"; do
        echo "cooling down..." >&2
        cool_down $COOLDOWN
        set_cpu_cap "$cap"
        read -r t mw temp < <(measure work)
        energy=$(awk -v t="$t" -v p="$mw" 'BEGIN { printf "%d", t * p / 1000 }')
        extra=$(awk -v t="$t" -v p="$mw" -v i="$idle_mw" 'BEGIN { printf "%d", t * (p - i) / 1000 }')
        printf '%-10s %8s %9s %10s %10s %7s\n' $(( cap / 1000 )) "$t" "$mw" "$energy" "$extra" "$temp" | tee -a "$OUT"
    done
    set_cpu_cap "$orig_cpu_max"
fi

if want ec; then
    echo -e "\n== ec: EC modes, all $(nproc) cores flat out for ${EC_SECONDS} s each" | tee -a "$OUT"
    echo "(choices: $(cat "$profile_dir/choices"))" | tee -a "$OUT"
    printf '%-12s %6s %9s %10s %10s %11s %7s\n' "mode" "jobs" "avg mW" "MHz 0-20s" "MHz end" "slows at s" "max C" | tee -a "$OUT"
    hw_max=$(cat $POLICY/cpuinfo_max_freq)
    for mode in $EC_MODES; do
        [[ " $(cat "$profile_dir/choices") " == *" $mode "* ]] || continue
        echo "cooling down before $mode..." >&2
        cool_down 60
        echo "$mode" | sudo tee "$profile_dir/profile" >/dev/null
        sleep 3
        read -r _ mw temp < <(measure flat_out)
        jobs_done=$(wc -l < "$WORK/done")
        # Fast-core clock: average over the first 20 s and the last 30 s, and
        # when it first stayed below 90% of the highest for 5 s.
        read -r start_mhz end_mhz slow_at < <(awk -v max="$hw_max" -v len="$EC_SECONDS" '
            { t = $1; f = $4 / 1000
              if (t <= 20) { a += f; na++ }
              if (t >= len - 30) { b += f; nb++ }
              if ($4 < max * 0.9) { if (below == "") below = t; if (t - below >= 5 && slow == "") slow = below }
              else below = "" }
            END { printf "%d %d %s\n", a / na, b / nb, (slow == "" ? "never" : slow) }' "$WORK/samples")
        printf '%-12s %6s %9s %10s %10s %11s %7s\n' "$mode" "$jobs_done" "$mw" "$start_mhz" "$end_mhz" "$slow_at" "$temp" | tee -a "$OUT"
    done
    echo "$orig_profile" | sudo tee "$profile_dir/profile" >/dev/null
fi

if want gpu; then
    read -r -a gfreqs < "$gpu/available_frequencies"
    ghw_max=$(printf '%s\n' "${gfreqs[@]}" | sort -n | tail -1)
    read -r -a gcaps < <(pick_caps "$ghw_max" "${gfreqs[@]}")
    echo -e "\n== gpu: GPU caps, glmark2 '$GPU_SCENE' off-screen for ${GPU_SECONDS} s" | tee -a "$OUT"
    printf '%-10s %8s %9s %10s %12s %7s\n' "cap MHz" "fps" "avg mW" "above idle" "mJ/frame" "max C" | tee -a "$OUT"
    for cap in "${gcaps[@]}"; do
        echo "cooling down..." >&2
        cool_down $COOLDOWN
        set_gpu_cap "$cap"
        read -r _ mw temp < <(measure render)
        fps=$(grep -o 'FPS: [0-9]*' "$WORK/glmark" | head -1 | grep -o '[0-9]*' || echo 0)
        per_frame=$(awk -v p="$mw" -v i="$idle_mw" -v f="$fps" 'BEGIN { printf "%.1f", (f > 0 ? (p - i) / f : 0) }')
        printf '%-10s %8s %9s %10s %12s %7s\n' $(( cap / 1000000 )) "$fps" "$mw" $(( mw - idle_mw )) "$per_frame" "$temp" | tee -a "$OUT"
    done
    set_gpu_cap "$orig_gpu_max"
fi

echo
echo "Wrote $OUT. 'above idle' is what the work itself cost."

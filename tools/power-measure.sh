#!/bin/bash
# Measure what the Surface Pro X's power controls do, to choose the settings
# for the kit's power profiles.
#
#   tools/power-measure.sh            all three tests, about 40 minutes
#   tools/power-measure.sh cpu ec     only the tests named (cpu, ec, gpu)
#
# Run it on battery (charger unplugged), with KDE's power profile on
# Balanced, the screen on at a fixed brightness and other apps closed. Don't
# touch the Surface while it runs. It needs sudo for the frequency limits and
# the EC mode, and puts every setting back at the end.
#
# The battery's power reading lags: the EC updates it only every 10-30 s at
# times and smooths it (it takes about 30 s to settle after the load
# changes; measured 14 Dec 2026). So every run lasts a few minutes, and the
# average power only counts the samples after the first SETTLE seconds.
#
# cpu: fast-core caps. For each cap on the fast cluster (cpu4-7; the
#      efficient cores cpu0-3 keep their full range) the fast cores run xz
#      flat out (one job per core) for CPU_SECONDS. Per cap: jobs finished
#      per minute (speed), the settled power, and the energy per job above
#      idle. Less energy per job means longer battery life; fewer jobs per
#      minute means the Surface feels slower.
# ec:  the EC's performance mode (the platform profile: low-power, balanced,
#      performance). In each mode, every core runs xz flat out for a few
#      minutes, long enough for the Surface to heat up and slow down. Per
#      mode: how much work got done, the average power, the fast cores'
#      clock at the start and at the end, how long until they first slowed
#      down, and the hottest temperature. If the modes come out the same,
#      the EC mode doesn't change anything Linux can see.
# gpu: GPU caps. For each cap on the GPU's top clock it renders a glmark2
#      scene off-screen at the screen's size for GPU_SECONDS. Per cap: frames
#      per second, the settled power, and the energy per frame above idle
#      (mJ).
#
# An idle measurement first gives the baseline (screen and the rest of the
# system), and the results are written to ~/power-measure-<date>.txt.

set -euo pipefail

POLICY=/sys/devices/system/cpu/cpufreq/policy4
BIG_CPUS=4-7
JOBS=4
SETTLE=60              # seconds before the power reading counts
IDLE_SECONDS=90
CPU_SECONDS=150        # cpu: length of each run
COOLDOWN=45            # cpu, gpu: seconds between runs
EC_SECONDS=150         # ec: length of each flat-out run
EC_MODES="low-power balanced performance"
GPU_SECONDS=120
GPU_SCENE=terrain
GPU_SIZE=1920x1280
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
# a command runs; print "<seconds> <average mW> <max temp C>", the average
# over the samples after the first SETTLE seconds. The samples stay in
# $WORK/samples ("<seconds since start> <mW> <C> <kHz>").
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
    awk -v s="$start" -v e="$end" -v settle="$SETTLE" \
        '{ if ($1 >= settle) { p += $2; n++ }; if ($3 > m) m = $3 }
         END { printf "%.1f %d %d\n", e - s, (n ? p / n : 0), m }' "$samples"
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

# xz loops for a while: flat_out <cpus> <loops> <seconds>. Each finished
# job adds a line to $WORK/done.
flat_out() {
    local j loops=()
    : > "$WORK/done"
    for (( j = 0; j < $2; j++ )); do
        ( while :; do taskset -c "$1" xz -6 -T1 -c "$WORK/data" > /dev/null && echo >> "$WORK/done"; done ) &
        loops+=($!)
    done
    sleep "$3"
    kill "${loops[@]}" 2>/dev/null || :
    pkill -f "xz -6 -T1 -c $WORK/data" 2>/dev/null || :
    wait "${loops[@]}" 2>/dev/null || :
}

# gpu: one glmark2 scene, off-screen, for GPU_SECONDS.
render() {
    $glmark --off-screen -s $GPU_SIZE -b "$GPU_SCENE:duration=$GPU_SECONDS" > "$WORK/glmark" 2>&1 || :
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

echo "Measuring idle power for ${IDLE_SECONDS} s (don't touch the Surface)..."
read -r _ idle_mw idle_temp < <(SETTLE=$(( IDLE_SECONDS / 2 )) measure sleep $IDLE_SECONDS)
echo "idle: ${idle_mw} mW, ${idle_temp} C" | tee -a "$OUT"

if want cpu; then
    read -r -a freqs < $POLICY/scaling_available_frequencies
    hw_max=$(cat $POLICY/cpuinfo_max_freq)
    read -r -a caps < <(pick_caps "$hw_max" "${freqs[@]}")

    echo -e "\n== cpu: fast-core caps, $JOBS xz loops on cpu$BIG_CPUS for ${CPU_SECONDS} s, power after ${SETTLE} s" | tee -a "$OUT"
    printf '%-10s %9s %9s %10s %12s %7s\n' "cap MHz" "jobs/min" "avg mW" "above idle" "J/job extra" "max C" | tee -a "$OUT"
    for cap in "${caps[@]}"; do
        echo "cooling down..." >&2
        cool_down $COOLDOWN
        set_cpu_cap "$cap"
        read -r t mw temp < <(measure flat_out $BIG_CPUS $JOBS $CPU_SECONDS)
        jobs_done=$(wc -l < "$WORK/done")
        read -r rate per_job < <(awk -v n="$jobs_done" -v t="$t" -v p="$mw" -v i="$idle_mw" \
            'BEGIN { r = n / t * 60; printf "%.1f %.1f\n", r, (r > 0 ? (p - i) / 1000 * 60 / r : 0) }')
        printf '%-10s %9s %9s %10s %12s %7s\n' $(( cap / 1000 )) "$rate" "$mw" $(( mw - idle_mw )) "$per_job" "$temp" | tee -a "$OUT"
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
        read -r _ mw temp < <(measure flat_out 0-$(( $(nproc) - 1 )) "$(nproc)" $EC_SECONDS)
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
    echo -e "\n== gpu: GPU caps, glmark2 '$GPU_SCENE' off-screen at $GPU_SIZE for ${GPU_SECONDS} s, power after ${SETTLE} s" | tee -a "$OUT"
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
echo "Wrote $OUT. 'above idle' is what the work itself cost (settled power minus idle)."

#!/bin/bash
# List what is switched on in the SC8180X while nothing in Linux uses it.
#
# The kit boots with clk_ignore_unused, so clocks the boot firmware left
# running are never switched off. A running clock keeps its PLL, the XO and
# often the CX rail in use, and the always-on subsystem (AOSS) can only sleep
# when all of those are released. This writes a read-only report of:
#
#   - clocks running in hardware with no Linux user (enable count 0)
#   - power domains that are on, with the devices in them
#   - regulators that are on, with their users
#   - interconnect (bus) bandwidth votes that aren't zero
#
# Usage: tools/power-leftovers.sh
# Writes /tmp/spx-power-leftovers.txt; send that file back. Changes nothing.
set -u

OUT=/tmp/spx-power-leftovers.txt
DBG=/sys/kernel/debug
sudo -v || exit 1

{
    echo "== kernel $(uname -r), command line:"
    echo "   $(cat /proc/cmdline)"
    echo

    echo "== clocks running in hardware with no Linux user"
    echo "   (enable count 0 but hardware enable Y: left on by the boot firmware)"
    echo "   GCC and display clock controller clocks (gcc_*, disp_cc_*) can be read back;"
    echo "   the kernel prints Y for every clock it can't switch (RPMh buffers, PHY"
    echo "   clocks, sleep_clk, cpufreq), so those are left out."
    sudo cat "$DBG/clk/clk_summary" 2>/dev/null |
        awk 'NR > 3 && $2 == "0" && $9 == "Y" && $1 ~ /^(gcc_|disp_cc_|gpu_cc_|video_cc_|cam_cc_)/ {
                 printf "   %-40s rate %s\n", $1, $5 }'
    echo
    echo "== clocks in use by Linux (enable count > 0)"
    sudo cat "$DBG/clk/clk_summary" 2>/dev/null |
        awk 'NR > 3 && $2 ~ /^[0-9]+$/ && $2 > 0 { printf "   %-40s count %s rate %s\n", $1, $2, $5 }'
    echo

    echo "== power domains that are on (with their devices)"
    sudo cat "$DBG/pm_genpd/pm_genpd_summary" 2>/dev/null |
        awk '/^[^ \/-]/ { show = ($2 == "on") } show'
    echo

    echo "== regulators (name, use count, open count, state, voltage)"
    sudo cat "$DBG/regulator/regulator_summary" 2>/dev/null
    echo

    echo "== interconnect votes that aren't zero (node, tag, average, peak)"
    sudo cat "$DBG/interconnect/interconnect_summary" 2>/dev/null |
        awk 'NR <= 3 || $(NF-1) != "0" || $NF != "0"'
} > "$OUT" 2>&1

echo "Wrote $OUT ($(wc -l < "$OUT") lines)."
echo "Clocks left running by the firmware: $(awk '/^== clocks running/{f=1;next} /^== /{f=0} f && / rate /' "$OUT" | wc -l)"
echo "Power domains on with no device: $(awk '/^== power domains/{f=1;next} /^== /{f=0} f' "$OUT" |
    awk '/^[^ ]/ { if (name != "" && !dev) print name; name = $1; dev = 0; next } /^    \// || /^    [a-z0-9]/ { dev = 1 } END { if (name != "" && !dev) print name }' |
    grep -v '^power-domain' | tr '\n' ' ')"
echo "Send the file back."

#!/bin/bash
# Find out where dracut spends its time when it builds an initramfs.
#
# Builds a test initramfs for the running kernel with dracut's debug output
# on, timestamps every line, and prints the longest pauses with the line that
# came just before each (that's what dracut was doing), plus a count of the
# steps in the "Resolving" phase. Your real initramfs isn't touched. Takes as
# long as a normal build (about 11 minutes on the Surface).
#
# Usage: tools/dracut-profile.sh      (send the report back)
#        The full log is kept in ~/dracut-profile.log.
set -u

log=~/dracut-profile.log
img=/var/tmp/dracut-profile.img

echo "Building a test initramfs with debug output (about 11 minutes)..."
sudo -v || exit 1
start=$(date +%s)
sudo dracut --debug -f --kver "$(uname -r)" "$img" 2>&1 | python3 -u -c '
import sys, time
t0 = time.monotonic()
for line in sys.stdin:
    sys.stdout.write("%9.3f %s" % (time.monotonic() - t0, line))
' > "$log"
sudo rm -f "$img"
echo "Done in $(( $(date +%s) - start )) s; $(wc -l < "$log") log lines."

echo
echo "== Versions"
rpm -q dracut
if strings /usr/lib/dracut/dracut-install 2>/dev/null | grep -q 'ldd'; then
    echo "dracut-install mentions ldd"
else
    echo "dracut-install doesn't mention ldd"
fi

python3 - "$log" <<'PYEOF'
import sys, re, collections
lines = []
for raw in open(sys.argv[1], errors="replace"):
    try:
        lines.append((float(raw[:9]), raw[10:].rstrip()[:220]))
    except ValueError:
        continue

print("\n== The 25 longest pauses (seconds, then the line before the pause)")
gaps = [(lines[i + 1][0] - lines[i][0], lines[i][1]) for i in range(len(lines) - 1)]
for gap, text in sorted(gaps, reverse=True)[:25]:
    print("%7.2f  %s" % (gap, text))

# A slow phase can also be thousands of short steps: count the lines of the
# "Resolving" phase by their first two words.
start = next((i for i, (_, t) in enumerate(lines) if "Resolving" in t and "***" in t and "done" not in t), None)
end = next((i for i, (_, t) in enumerate(lines) if "Resolving" in t and "***" in t and "done" in t), None)
if start is not None and end is not None:
    print("\n== Resolving phase: %.0f s, %d lines; most common:" % (lines[end][0] - lines[start][0], end - start))
    words = collections.Counter(" ".join(re.sub(r"[0-9]+", "N", t).split()[:2]) for _, t in lines[start:end])
    for w, n in words.most_common(15):
        print("%7d  %s" % (n, w))
    print("\n   20 lines from the middle of it:")
    mid = (start + end) // 2
    for _, t in lines[mid:mid + 20]:
        print("   " + t)
else:
    print("\n(no Resolving phase found in the log)")

print("\n== Phases")
for t, text in lines:
    if "***" in text:
        print("%9.1f  %s" % (t, text[:110]))
PYEOF

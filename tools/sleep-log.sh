#!/bin/bash
# Log every system sleep and wake-up on the Surface Pro X, to find out why
# long sleeps (hours) end in a hang.
#
#   tools/sleep-log.sh            install the logging (runs sudo)
#   tools/sleep-log.sh --show     print the log
#   tools/sleep-log.sh --remove   remove the logging
#
# A systemd system-sleep hook (in /usr/lib/systemd/system-sleep, the only
# directory systemd runs these from) writes to /var/log/spx-sleep.log before each
# sleep and after each wake-up, and syncs it to disk right away, so the
# entries survive a forced restart. Each entry has the time, the battery
# state, the kernel's sleep counters (successes, failures, the last device
# that failed), and after waking the interrupt that woke the system and the
# wakeup sources that fired. The hook also turns on pm_debug_messages, so
# the kernel logs every short wake-up inside suspend-to-idle too (in the
# journal: journalctl -k | grep -E 'PM:|s2idle').
#
# The hook only logs; it doesn't stop or start anything.

set -euo pipefail

HOOK=/usr/lib/systemd/system-sleep/spx-sleep-log
# Earlier versions put it here, where systemd never runs it.
OLD_HOOK=/etc/systemd/system-sleep/spx-sleep-log
LOG=/var/log/spx-sleep.log

case "${1:-}" in
--remove)
    sudo rm -f "$HOOK" "$OLD_HOOK"
    echo 0 | sudo tee /sys/power/pm_debug_messages >/dev/null 2>&1 || :
    echo "Removed $HOOK. The log stays in $LOG (delete it with: sudo rm $LOG)."
    exit 0
    ;;
--show)
    sudo cat "$LOG" 2>/dev/null || echo "No log yet ($LOG)."
    exit 0
    ;;
"")
    ;;
*)
    echo "Usage: $0 [--show|--remove]" >&2
    exit 1
    ;;
esac

sudo rm -f "$OLD_HOOK"
sudo mkdir -p "$(dirname "$HOOK")"
sudo tee "$HOOK" >/dev/null <<'HOOK_EOF'
#!/bin/sh
# Installed by surface-pro-x-fedora tools/sleep-log.sh: logs sleep and wake.
# $1 is "pre" or "post", $2 the sleep type (suspend, hibernate, ...).
LOG=/var/log/spx-sleep.log

stats() {
    for f in success fail last_failed_dev last_failed_errno last_failed_step; do
        printf ' %s=%s' "$f" "$(cat /sys/power/suspend_stats/$f 2>/dev/null)"
    done
    echo
}

battery() {
    for b in /sys/class/power_supply/*; do
        [ "$(cat "$b/type" 2>/dev/null)" = Battery ] || continue
        echo "  battery: $(cat "$b/capacity" 2>/dev/null)% $(cat "$b/status" 2>/dev/null)"
    done
}

# Wakeup sources whose event count changed since the last "pre" entry.
wakeups() {
    ws=/sys/kernel/debug/wakeup_sources
    [ -r $ws ] || return 0
    awk 'NR > 1 { print $1, $2 }' $ws > /run/spx-sleep-ws.now
    if [ -f /run/spx-sleep-ws.pre ]; then
        awk 'NR == FNR { pre[$1] = $2; next }
             ($1 in pre) && $2 != pre[$1] { printf "  woke: %s (+%d)\n", $1, $2 - pre[$1] }' \
            /run/spx-sleep-ws.pre /run/spx-sleep-ws.now
    fi
}

{
    case "$1" in
    pre)
        echo 1 > /sys/power/pm_debug_messages 2>/dev/null
        [ -r /sys/kernel/debug/wakeup_sources ] &&
            awk 'NR > 1 { print $1, $2 }' /sys/kernel/debug/wakeup_sources > /run/spx-sleep-ws.pre
        printf '%s  SLEEP (%s), kernel %s\n' "$(date '+%F %T')" "$2" "$(uname -r)"
        printf '  before:'; stats
        battery
        ;;
    post)
        printf '%s  WAKE\n' "$(date '+%F %T')"
        printf '  after:'; stats
        echo "  wakeup irq: $(cat /sys/power/pm_wakeup_irq 2>/dev/null || echo none)"
        battery
        wakeups
        ;;
    esac
} >> "$LOG" 2>&1
sync "$LOG"
HOOK_EOF
sudo chmod 0755 "$HOOK"
sudo restorecon "$HOOK" 2>/dev/null || :
echo 1 | sudo tee /sys/power/pm_debug_messages >/dev/null 2>&1 || :

echo "Installed $HOOK; it logs to $LOG."
echo "Show the log with: $0 --show"

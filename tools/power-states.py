#!/usr/bin/env python3
"""Show which low-power states the Surface Pro X reaches, awake or asleep.

The SC8180X saves real power only in its deep states: a CPU core powered
down, the whole CPU cluster off, and finally the always-on subsystem (AOSS)
asleep with the CX rail collapsed and DDR in self-refresh. This takes a
snapshot of every counter for those states, waits (or sleeps the Surface),
takes another, and prints what changed:

- the PSCI and cpuidle setup from the kernel log
- time in each CPU idle state, per core type (4 small, 4 big)
- the CPU cluster's PM domain states (cluster off, AOSS sleep)
- RPMh sleep statistics (qcom_stats: AOSS sleep, CX collapse, DDR), the
  hardware's own record of how often and how long it slept, and the sleep
  statistics of each DSP (modem, adsp, cdsp, slpi), which all have to be
  asleep before the AOSS can sleep
- the interrupts and wakeup sources that fired most
- energy used and the average power, from the battery (run on battery)
- devices kept active by runtime PM (awake test only)

Usage:
  sudo tools/power-states.py            awake idle test, 120 s (leave it alone)
  sudo tools/power-states.py --idle 300 awake idle test, 300 s
  sudo tools/power-states.py --sleep    sleep test: suspends the Surface, wake
                                        it after 10+ minutes, report follows
  sudo tools/power-states.py --watch 60 live view: wake-up interrupts per
                                        second, every 2 s (close apps, turn
                                        the screen off and watch what changes)
  sudo tools/power-states.py --ipi 10   which kernel code sends the "function
                                        call" interrupts (needs event tracing,
                                        kernel 6.18.3-40 or later)
Send the whole output back.
"""
import glob
import os
import re
import subprocess
import sys
import time

DEBUGFS = "/sys/kernel/debug"
TICKS_PER_S = 19_200_000  # qcom_stats durations are in 19.2 MHz timer ticks


def read(path, default=None):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return default


def to_int(text, default=0):
    try:
        return int(text)
    except (TypeError, ValueError):
        return default


def cpuidle():
    """{(cpu, state name): (usage, time us)}, including the s2idle counters."""
    out = {}
    for cpu_dir in sorted(glob.glob("/sys/devices/system/cpu/cpu[0-9]*")):
        cpu = int(re.search(r"(\d+)$", cpu_dir).group(1))
        for st in sorted(glob.glob(cpu_dir + "/cpuidle/state*")):
            name = read(st + "/name", os.path.basename(st))
            out[(cpu, name)] = (to_int(read(st + "/usage")), to_int(read(st + "/time")))
            if os.path.isdir(st + "/s2idle"):
                out[(cpu, name + " (s2idle)")] = (to_int(read(st + "/s2idle/usage")),
                                                  to_int(read(st + "/s2idle/time")))
    return out


def genpd_states():
    """CPU and cluster PM domains: {(domain, state): (time ms, usage, rejected)}."""
    out = {}
    for d in sorted(glob.glob(DEBUGFS + "/pm_genpd/*")):
        name = os.path.basename(d)
        if not re.search(r"cpu|cluster|psci", name):
            continue
        text = read(d + "/idle_states", "")
        for line in text.splitlines()[1:]:
            f = line.split()
            # State names come from the device tree, or S<n> if it has none.
            if len(f) >= 4 and all(x.isdigit() for x in f[1:4]):
                out[(name, f[0])] = (to_int(f[1]), to_int(f[2]), to_int(f[3]))
    return out


def qcom_stats():
    """{name: (count, accumulated ticks)} from the qcom_stats debugfs files."""
    try:
        subprocess.run(["modprobe", "qcom_stats"], stderr=subprocess.DEVNULL)
    except OSError:
        pass
    out = {}
    # aosd, cxsd and ddr are the RPMh SoC stats; the others are each DSP's
    # own sleep stats from SMEM. Skip apss: its SMEM item (631) is past the
    # end of the Surface's SMEM item table, and reading it trips a kernel
    # warning (smem.c, item >= item_count) with a full backtrace every time.
    for p in sorted(glob.glob(DEBUGFS + "/qcom_stats/*")):
        if os.path.basename(p) in ("apss", "ddr_stats"):
            continue
        text = read(p, "")
        count = re.search(r"Count:\s*(\d+)", text)
        acc = re.search(r"Accumulated Duration:\s*(\d+)", text)
        if count:
            out[os.path.basename(p)] = (int(count.group(1)), int(acc.group(1)) if acc else 0)
    return out


def interrupts():
    out = {}
    for line in (read("/proc/interrupts", "") or "").splitlines()[1:]:
        f = line.split()
        if not f or not f[0].endswith(":"):
            continue
        counts = []
        rest = []
        for x in f[1:]:
            if x.isdigit() and not rest:
                counts.append(int(x))
            else:
                rest.append(x)
        out[f[0][:-1]] = (sum(counts), " ".join(rest[-3:]))
    return out


def wakeup_sources():
    out = {}
    text = read(DEBUGFS + "/wakeup_sources", "")
    for line in text.splitlines()[1:]:
        f = line.split()
        if len(f) >= 5:
            # name active_count event_count wakeup_count expire_count ...
            out[f[0]] = (to_int(f[1]), to_int(f[2]), to_int(f[3]))
    return out


def battery():
    b = "/sys/class/power_supply/BAT1"
    return {"energy_uWh": to_int(read(b + "/energy_now")),
            "status": read(b + "/status", "?"),
            "capacity": read(b + "/capacity", "?")}


def snapshot():
    return {
        "boottime": time.clock_gettime(time.CLOCK_BOOTTIME),
        "monotonic": time.clock_gettime(time.CLOCK_MONOTONIC),
        "cpuidle": cpuidle(),
        "genpd": genpd_states(),
        "qcom": qcom_stats(),
        "irq": interrupts(),
        "wake": wakeup_sources(),
        "bat": battery(),
        "suspends": to_int(read("/sys/power/suspend_stats/success")),
    }


def header():
    print("== kernel:", os.uname().release)
    try:
        log = subprocess.run(["dmesg"], capture_output=True, text=True).stdout
    except OSError:
        log = ""
    for line in log.splitlines():
        if re.search(r"psci|cpuidle|CPU PM domain|OSI|qcom_stats", line, re.I):
            print("   " + line.strip())
    print("   cpuidle driver:", read("/sys/devices/system/cpu/cpuidle/current_driver", "?"),
          "governor:", read("/sys/devices/system/cpu/cpuidle/current_governor_ro",
                            read("/sys/devices/system/cpu/cpuidle/current_governor", "?")))
    print("   mem_sleep:", read("/sys/power/mem_sleep", "?"))
    if not os.path.isdir(DEBUGFS + "/pm_genpd"):
        print("   (debugfs not mounted: no PM domain, wakeup source or qcom_stats data)")


def report(a, b, asleep):
    total = b["boottime"] - a["boottime"]
    awake = b["monotonic"] - a["monotonic"]
    slept = total - awake
    print(f"\n== time: {total:.0f} s in total, {slept:.0f} s suspended, "
          f"{b['suspends'] - a['suspends']} suspend(s)")

    used = a["bat"]["energy_uWh"] - b["bat"]["energy_uWh"]
    print(f"== battery: {a['bat']['status']} -> {b['bat']['status']}, "
          f"{a['bat']['capacity']}% -> {b['bat']['capacity']}%")
    if a["bat"]["status"] == "Discharging" and used > 0:
        print(f"   used {used / 1e6:.3f} Wh, average {used / 1e6 / (total / 3600):.2f} W "
              "(the EC's reading is coarse; longer runs are more accurate)")
    else:
        print("   (not on battery or no change: no power figure; unplug the charger)")

    base = slept if asleep else awake
    if asleep:
        print("\n== CPU idle states during sleep (one entry per core means it stayed "
              "there; the time can't be measured while suspended)")
    else:
        print("\n== CPU idle states (share of the test time, "
              "averaged over the cores of each type)")
    groups = {"small cores 0-3": range(0, 4), "big cores 4-7": range(4, 8)}
    names = sorted({n for (_, n) in b["cpuidle"]}, key=lambda n: (("s2idle" in n), n))
    for gname, cpus in groups.items():
        for n in names:
            if asleep != ("s2idle" in n):
                continue
            du = dt = 0
            for c in cpus:
                ua, ta = a["cpuidle"].get((c, n), (0, 0))
                ub, tb = b["cpuidle"].get((c, n), (0, 0))
                du += ub - ua
                dt += tb - ta
            if asleep:
                # sched_clock stops while every CPU is frozen in s2idle, so
                # the s2idle time counters stay near 0; only entries count.
                print(f"   {gname:16} {n:24} entered {du} times")
            elif base > 0:
                share = dt / 1e6 / base / len(cpus) * 100
                print(f"   {gname:16} {n:24} {share:6.1f}%  entered {du} times")

    print("\n== CPU and cluster PM domain states (time, entries, rejected)")
    if not b["genpd"]:
        print("   none found (no hierarchical CPU topology in use, or no debugfs)")
    for key in sorted(b["genpd"]):
        ta, ua, ra = a["genpd"].get(key, (0, 0, 0))
        tb, ub, rb = b["genpd"][key]
        if tb - ta or ub - ua or rb - ra or "cluster" in key[0]:
            print(f"   {key[0]:32} {key[1]:3} {(tb - ta) / 1000:9.1f} s  "
                  f"entered {ub - ua:7}  rejected {rb - ra}")

    print("\n== RPMh sleep statistics (qcom_stats; DSPs that aren't running show nothing)")
    if not b["qcom"]:
        print("   none found (qcom_stats not loaded, no debugfs, or no rpmh-stats node)")
    for name in sorted(b["qcom"]):
        ca, aa = a["qcom"].get(name, (0, 0))
        cb, ab = b["qcom"][name]
        print(f"   {name:10} entered {cb - ca:7} times, {(ab - aa) / TICKS_PER_S:9.1f} s "
              f"(total since boot: {cb} times)")

    print("\n== interrupts that fired most")
    deltas = []
    for irq, (cb, desc) in b["irq"].items():
        ca = a["irq"].get(irq, (0, ""))[0]
        if cb - ca > 0:
            deltas.append((cb - ca, irq, desc))
    for d, irq, desc in sorted(deltas, reverse=True)[:15]:
        print(f"   {irq:>6} {d:9}  {desc}  ({d / max(total, 1):.1f}/s)")

    print("\n== wakeup sources (events, wakeups)")
    rows = []
    for name, (_, eb, wb) in b["wake"].items():
        _, ea, wa = a["wake"].get(name, (0, 0, 0))
        if eb - ea or wb - wa:
            rows.append((wb - wa, eb - ea, name))
    for w, e, name in sorted(rows, reverse=True)[:12]:
        print(f"   {name:40} events {e:6}  wakeups {w}")
    if not rows:
        print("   none")

    if not asleep:
        print("\n== platform devices kept active by runtime PM")
        active = []
        for d in sorted(glob.glob("/sys/bus/platform/devices/*")):
            if read(d + "/power/runtime_status") == "active" and \
               read(d + "/power/control") == "auto":
                active.append(os.path.basename(d))
        print("   " + (", ".join(active) if active else "none"))


WATCH = [  # (column title, how to find the interrupt in /proc/interrupts)
    ("calls", lambda irq, desc: irq == "IPI1"),
    ("irqwork", lambda irq, desc: irq == "IPI5"),
    ("resched", lambda irq, desc: irq == "IPI0"),
    ("timer", lambda irq, desc: desc.endswith("arch_timer")),
    ("rsc", lambda irq, desc: desc.endswith("apps_rsc")),
    ("gpu", lambda irq, desc: desc.endswith("gpu-irq")),
    ("display", lambda irq, desc: desc.endswith(" msm")),
]


def watch(seconds):
    """Print interrupt rates every 2 s, plus cluster power-down entries."""
    print("Per second: function-call, IRQ-work and reschedule IPIs, timer ticks,")
    print("RPMh requests (rsc), GPU and display interrupts, cluster power-downs.\n")
    print("  time  " + "".join(f"{t:>9}" for t, _ in WATCH) + "  cluster  rejected")
    prev, prev_pd, prev_t = interrupts(), genpd_states(), time.monotonic()
    end = prev_t + seconds
    while time.monotonic() < end:
        time.sleep(2)
        now, now_pd, t = interrupts(), genpd_states(), time.monotonic()
        dt = t - prev_t
        cols = []
        for _, match in WATCH:
            d = sum(c - prev.get(i, (0, ""))[0] for i, (c, desc) in now.items() if match(i, desc))
            cols.append(f"{d / dt:9.0f}")
        ent = rej = 0
        for key, (_, u, r) in now_pd.items():
            if "cluster" in key[0]:
                _, ua, ra = prev_pd.get(key, (0, 0, 0))
                ent += u - ua
                rej += r - ra
        print(f"{seconds - (end - t):6.0f}" + "".join(cols) +
              f"{ent / dt:9.1f}{rej / dt:10.1f}", flush=True)
        prev, prev_pd, prev_t = now, now_pd, t


def trace_ipis(seconds):
    """Count IPIs by the task and kernel code that sent them (tracepoints)."""
    tr = "/sys/kernel/tracing"
    if not os.path.isdir(tr + "/events/ipi"):
        sys.exit("No IPI tracepoints: this kernel has no event tracing "
                 "(kernel 6.18.3-40 or later turns it on).")
    events = ["ipi/ipi_send_cpu", "ipi/ipi_send_cpumask"]

    def put(path, value):
        with open(f"{tr}/{path}", "w") as f:
            f.write(value)

    put("tracing_on", "0")
    put("trace", "")
    put("buffer_size_kb", "8192")
    for e in events:
        put(f"events/{e}/enable", "1")
    print(f"Tracing IPIs for {seconds} s. Leave the Surface alone.", flush=True)
    put("tracing_on", "1")
    time.sleep(seconds)
    put("tracing_on", "0")
    for e in events:
        put(f"events/{e}/enable", "0")
    counts = {}
    with open(tr + "/trace") as f:
        for line in f:
            m = re.match(r"\s*(.+?)-\d+\s+\[\d+\].*?ipi_send_cpu(?:mask)?: .*"
                         r"callsite=(\S+) callback=(\S+)", line)
            if m:
                key = (m.group(1).strip(), m.group(2).split("+")[0], m.group(3).split("+")[0])
                counts[key] = counts.get(key, 0) + 1
    put("trace", "")
    total = sum(counts.values())
    print(f"\n== {total} IPIs sent ({total / seconds:.0f}/s), by sender, call site and callback")
    for (comm, site, cb), n in sorted(counts.items(), key=lambda kv: -kv[1])[:20]:
        print(f"   {n / seconds:8.1f}/s  {comm:20} {site:36} {cb}")


def main():
    if os.geteuid() != 0:
        sys.exit("Run with sudo: sudo tools/power-states.py "
                 "[--idle SECONDS | --sleep | --watch SECONDS | --ipi SECONDS]")
    def arg(name, default):
        if name not in sys.argv:
            return None
        i = sys.argv.index(name)
        return int(sys.argv[i + 1]) if i + 1 < len(sys.argv) else default

    if "--watch" in sys.argv:
        try:
            return watch(arg("--watch", 60))
        except KeyboardInterrupt:
            return None
    if "--ipi" in sys.argv:
        return trace_ipis(arg("--ipi", 10))
    asleep = "--sleep" in sys.argv
    seconds = arg("--idle", 120) or 120

    header()
    a = snapshot()
    if a["bat"]["status"] != "Discharging":
        print("\nNote: the battery isn't discharging; unplug the charger for a power figure.")

    if asleep:
        print("\nSuspending now. Wake the Surface after at least 10 minutes;"
              " the report follows a few seconds after resume.", flush=True)
        time.sleep(2)
        subprocess.run(["systemctl", "suspend"])
        deadline = time.time() + 12 * 3600
        while to_int(read("/sys/power/suspend_stats/success")) == a["suspends"]:
            if time.time() > deadline:
                sys.exit("No resume seen after 12 hours.")
            time.sleep(1)
        time.sleep(5)
    else:
        print(f"\nMeasuring for {seconds} s. Leave the Surface alone (screen on is fine).",
              flush=True)
        time.sleep(seconds)

    b = snapshot()
    report(a, b, asleep)


if __name__ == "__main__":
    main()

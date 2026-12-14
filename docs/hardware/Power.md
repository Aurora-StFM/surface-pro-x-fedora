# Power profiles

KDE's power slider (Power Save, Balanced, Performance) switches tuned
profiles through tuned-ppd. Fedora's stock profiles are written for laptops
and servers with Intel and AMD controls, so on the Surface Pro X they did
little: Power Save only changed the disk writeback interval, and
Performance pinned every core at its top clock. `surface-pro-x-support`
1.21 adds Surface versions of them.

| KDE setting | tuned profile | On the Surface Pro X |
|---|---|---|
| Power Save | `powersave` | fast cores (cpu4-7) capped at 1536 MHz, GPU capped at 315 MHz, EC in low-power mode |
| Balanced, on battery | `balanced-battery` | fast cores capped at 2362 MHz, EC balanced |
| Balanced, on the charger | `balanced` | no caps, EC balanced |
| Performance | `throughput-performance` | no caps, EC in performance mode, schedutil (clocks follow the load) |

The efficient cores (cpu0-3) always keep their full range, so the desktop
stays smooth in every profile.

## Why these settings

Measured with `tools/power-measure.sh` on battery (14 Dec 2026), steady
load, power above idle:

| Fast-core cap | Work done | Power | Energy per job |
|---|---|---|---|
| 2995 MHz (top) | 100% | +5.2 W | 100% |
| 2362 MHz | 90% | +3.8 W | 81% |
| 1882 MHz | 62% | +2.0 W | 62% |
| 1421 MHz | 50% | +1.4 W | 54% |

| GPU cap | Frames | Power | Energy per frame |
|---|---|---|---|
| 514 MHz (top) | 100% | +4.8 W | 100% |
| 405 MHz | 88% | +3.9 W | 92% |
| 315 MHz | 78% | +3.1 W | 84% |
| 256 MHz | 68% | +2.4 W | 72% |

- Power Save caps the fast cores at 1536 MHz, between the 1882 and
  1421 MHz rows: about half the top speed for under a third of the power.
- The fast cores' top clocks cost the most: the step from 2362 to 2995 MHz
  adds 36% power for 11% more work. Balanced on battery drops them.
- The EC's performance mode made no difference under 150 s of all cores
  flat out, and the Surface didn't throttle (at most 49 C). So pinning the
  clocks in Performance gained nothing; schedutil gives the same speed
  under load and saves power at idle. The profiles still set the EC mode,
  as Windows does.
- Idle is about 5.5-6 W with the screen on, so under light use the screen
  and the rest of the system use more than the CPU.

The battery's power reading lags the real draw by about 30 s (the EC
smooths it), so measurements need minutes-long runs; see
[Hardware findings](../development/Hardware-findings.md).

## Checking and changing them

`tools/power-profile-check.sh` shows what each KDE setting actually sets.
The profiles are installed in `/etc/tuned/profiles/<name>/tuned.conf` (in the kit: `support/files/tuned/`); each
includes Fedora's profile of the same name. They're configuration files,
so local edits survive package updates. After editing one, run
`sudo systemctl restart tuned`.

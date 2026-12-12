# Sensors

Screen rotation through the accelerometer. The ambient light sensor driver is
blacklisted for now (sleep hangs while it's loaded); see the
[Roadmap](../Roadmap.md).

The accelerometer, gyroscope and magnetometer are on the Qualcomm sensor DSP (SLPI), not on the main processor. Getting them working takes three parts:

- **Kernel:** patch `0004` adds the SLPI to the device tree and enables FastRPC. Both are included in kernel-spx 6.18.3-7 and later.
- **Files from Windows:** the DSP firmware `qcslpi8180.mbn` and the sensor configuration JSONs. Windows is on another drive, so copy these before you start (see below).
- **Userspace:**
  - [hexagonrpcd](https://github.com/linux-msm/hexagonrpc) serves the configuration to the DSP.
  - [libssc](https://codeberg.org/DylanVanAssche/libssc) reads the sensors.
  - [iio-sensor-proxy](https://gitlab.freedesktop.org/hadess/iio-sensor-proxy) is built with `-Dssc-support=enabled`, and KDE reads it.

**Copy files from Windows.** Do this once, in an administrator PowerShell, with a USB stick on `D:`:

```powershell
$dst = "D:\spx-windows-drivers"
$repo = "$env:SystemRoot\System32\DriverStore\FileRepository"
Get-ChildItem $repo -Directory | Where-Object { $_.Name -match '^(qc|surfaceprox|surface)' } |
  ForEach-Object { robocopy $_.FullName (Join-Path $dst $_.Name) /E /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null }
```

**Set up on the Surface:**

```bash
./tools/setup-sensors.sh /run/media/$USER/<stick>/spx-windows-drivers
sudo reboot
```

The script builds the three projects into `/usr/local`, so Fedora's packages are untouched. Before building, it applies the kit's fixes from `tools/patches/` (see below). It also installs the udev rule, an iio-sensor-proxy drop-in and `spx-sensors.service`, which starts the DSP and hexagonrpcd at boot. Undo it with `./tools/setup-sensors.sh --remove`.

To rebuild and reinstall the sensor stack later, for example after the kit's patches changed, run `./tools/setup-sensors.sh --rebuild`. It doesn't need the Windows files again.

**The kit's fixes** (`tools/patches/`):

- **libssc:** waiting for the sensor used 100% CPU, sometimes for minutes after boot while the sensor DSP starts; and a second open of the same sensor while one was still pending crashed iio-sensor-proxy (use-after-free).
- **iio-sensor-proxy:** while libssc waited, a client releasing and claiming the accelerometer again (KWin does this when its request times out) opened the sensor a second time in the middle of the first open, which triggered that crash. The driver now applies such requests after the open finishes.
- **iio-sensor-proxy:** KDE's auto-rotate setting was missing after every boot until you logged out and back in. iio-sensor-proxy goes on D-Bus before it has found the sensors, KWin asks then and gets "no accelerometer", and iio-sensor-proxy only told programs that had already claimed a sensor when it found one. It now announces the sensors to everyone.
- iio-sensor-proxy also restarts after a crash now (`Restart=on-failure` in its drop-in).

Known limits:

- **Accelerometer only for now.** With the compass also enabled, the accelerometer stops delivering data.
- **The tilt direction may be inverted.** This does not affect screen rotation.
- **The DSP cannot save its registry.** hexagonrpcd is read-only, so the DSP logs refused writes and works from its in-memory registry.
- **The sensor DSP crashes after waking from sleep.** It restarts itself, and `spx-sensors.service` restarts `hexagonrpcd` and iio-sensor-proxy after it (installed by `tools/setup-sensors.sh` since December 2026), so rotation comes back after a few seconds.

**Rotation only in tablet mode.** KDE's "Only when in tablet mode" follows the Type Cover's position, which the Surface reports as `laptop`, `closed`, `folded-back`, `folded-canvas`, `book` or `disconnected` (see it with `cat /sys/bus/surface_aggregator/devices/*/state`). The Surface reports `book` whenever it's turned upright and the cover isn't flat against the back: both from `laptop` (used as a laptop) and from `folded-back` (used as a tablet). From kernel-spx 6.18.3-15, `book` keeps whichever mode the Surface was in, so it rotates as a tablet and stays in landscape as a laptop. (Kernel -14 always counted `book` as laptop mode, which snapped the screen back to landscape in tablet use.)

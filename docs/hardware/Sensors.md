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

The script builds the three projects into `/usr/local`, so Fedora's packages are untouched. It also installs the udev rule, an iio-sensor-proxy drop-in and `spx-sensors.service`, which starts the DSP and hexagonrpcd at boot. Undo it with `./tools/setup-sensors.sh --remove`.

Known limits:

- **Accelerometer only for now.** With the compass also enabled, the accelerometer stops delivering data.
- **The tilt direction may be inverted.** This does not affect screen rotation.
- **The DSP cannot save its registry.** hexagonrpcd is read-only, so the DSP logs refused writes and works from its in-memory registry.

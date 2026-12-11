# Roadmap

What's left to do, roughly in order of priority. Finished items move to
"Recently done" at the bottom; the details of how things work are in
[Hardware findings](development/Hardware-findings.md), and the current state of the
working install is in [Handover](development/Handover.md).

## Next up

- **Ambient light sensor and sleep.** The `tcs3430` driver (patch 0010) reads
  the sensor correctly, but with it loaded, system sleep hangs: the screen and
  backlight go off, and only holding the power button gets out of it. The
  driver is blacklisted by default since `surface-pro-x-support` 1.15, so KDE's
  automatic brightness isn't available. What's known:
  - Sleep works with the driver unloaded (`modprobe -r tcs3430`).
  - It hangs with kernel -12 (driver powers the chip off on suspend and sets
    it up again on resume), also in `pm_test=devices` mode, so the hang is
    in the device suspend/resume path, not in the low-power state itself.
  - It still hangs with kernel -13 and `sleep_skip=3`, where the driver's
    suspend and resume steps do nothing, with automatic brightness off (no
    one reading the sensor).
  - The Type Cover stays in standby after the hang, so the kernel never gets
    far enough into resume to wake it. A frozen kernel can't save its log.
  - Ideas to try: a persistent kernel log across the hang (pstore/ramoops),
    unbinding the driver instead of unloading it, powering the chip off from
    the probe path and leaving it off, and checking the I2C controller's
    (`888000.i2c`) runtime PM state around suspend.
- **KWin tablet mode at login.** In laptop position the screen sometimes
  rotates, although "Only when in tablet mode" is set. The cover's tablet-mode
  switch works, and KWin follows it once the cover has been folded. Suspected
  cause: KWin starts before the switch device exists, falls back to guessing
  from the input devices (touchscreen, no touchpad yet: "tablet"), and doesn't
  read the switch's state when it appears. To confirm: right after login,
  without folding the cover, `busctl --user get-property org.kde.KWin
  /org/kde/KWin org.kde.KWin.TabletModeManager tabletMode`. If that is `b
  true`, load the Surface aggregator and KIP drivers in the initramfs so the
  switch exists before KWin starts.
- **Smaller kernels on /boot.** The installer makes a 1 GiB `/boot`. Each
  kernel's initramfs is 168 MB because it's built generic (`hostonly="no"`),
  so the same system boots from USB and from the internal drive. After
  installing to the internal drive, a host-only initramfs would be several
  times smaller. (The other half of the problem, all device trees being
  copied to `/boot`, is fixed in support 1.15.)

## Kit: steps that are still manual

- **Widevine** (Spotify and other DRM video in Firefox): set up by hand with
  AsahiLinux's widevine-installer. Add it to the README or a `tools/` script.
- **FEX** (x86 apps): `dnf install fex-emu fex-emu-utils`, removing
  `qemu-user-static` and `binfmt-dispatcher`, and `~/.fex-emu/Config.json`
  with the GL and Vulkan thunks. Turn this into `tools/setup-fex.sh`.
- **GTK 4 apps:** per-app `GSK_RENDERER=ngl` flatpak overrides. Document a
  list, or find a fix that works system-wide.
- **Fresh install test:** build an image from the current kit (Fedora 45 is
  out) and follow the README from scratch on the Surface; every extra step
  needed is a bug in the kit.

## Hardware and features not working yet

- **Proximity sensor** (ADUX1080, behind the sensor DSP).
- **Compass together with the accelerometer:** with both enabled, the
  accelerometer stops delivering data.
- **Audio:**
  - start the audio DSP automatically at boot (deliberately on hold for now)
  - microphones
  - the phantom headphone jack (the codec reports a plug; MBHC)
  - "Memory_map_regions failed" on the first stream after the DSP starts
  - pause/play spam to media players when PipeWire starts (low priority)
- **Sensor DSP crash:** the SLPI's `sensor_process` sometimes crashes,
  reliably right after waking from sleep.
- **Spotify x86 under FEX:** shows "Page Unresponsive"; try `--no-sandbox
  --no-zygote`, then a launcher and menu entry.
- **Vesktop glitches** (only `--disable-gpu-compositing` helps, too slow), and
  report the turnip GMEM corruption to Mesa.
- **Cameras** and **LTE**.

## Recently done

- Kernel-spx 6.18.3-13: `tcs3430` `sleep_skip` test switch, lux default 27400
  (calibrated against a phone).
- Support 1.15: light sensor blacklisted, only the Surface's device tree kept
  on `/boot`.
- Support 1.14: stale boot entries of the image's first kernel are removed,
  `systemd-repart` is masked on the installed system; the image build uses
  only the newest RPMs.
- Kernel-spx 6.18.3-12: new `tcs3430` light sensor driver (the chip is a
  TCS3430, not the APDS9960 the device tree described).
- Support 1.12/1.13: audio DSP stopped around sleep; touch restarted after
  resume.
- README builds on a native Fedora PC; WSL steps in [Building on Windows (WSL)](Building-on-Windows.md).

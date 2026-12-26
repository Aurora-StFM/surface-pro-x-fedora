# Fedora KDE for the Surface Pro X

An unofficial kit that builds Fedora KDE Plasma for the Microsoft Surface
Pro X (SQ1/SQ2) and installs it next to Windows (dual boot) or on its own,
using the whole drive.

It reuses the work of the
[linux-surface Surface Pro X project](https://github.com/linux-surface/surface-pro-x):
its `spx/v6.18.3` kernel with the Surface Pro X device tree, its firmware set
(modem/WiFi DSP, GPU, Bluetooth) and the kernel arguments from its wiki. The
kit packages all of this the Fedora way, as signed RPMs plus a few
integration files, on top of the official Fedora KDE aarch64 disk image.

> [!WARNING]
> **Experimental.**
>
> - **Built with heavy use of AI tools.** The kit was written with an AI
>   assistant (Claude) and tested by one person on one Surface Pro X SQ1.
>   Read the scripts before running them as root.
> - **Not affiliated with or endorsed by
>   [linux-surface](https://github.com/linux-surface)**, whose kernel and
>   firmware work it packages. Please don't report problems with this kit to
>   linux-surface; open an issue here instead.
> - **Not an official Fedora product**, and not affiliated with or endorsed
>   by the Fedora Project. Fedora and the Fedora logo are trademarks of Red
>   Hat, Inc.; the name is used here only to say which distribution the kit
>   builds on. The kit publishes build scripts and add-on packages only, not
>   ready-made disk images: each user builds their own image from the
>   official Fedora image. Systems set up with this kit run a non-Fedora
>   kernel and firmware, so please don't report problems with them to
>   Fedora's Bugzilla or forums.

> [!NOTE]
> **About the SQ1.** The device tree is labelled "SQ2", but the SQ1 and SQ2
> use the same Qualcomm SC8180X platform. The kit has been tested on an SQ1,
> booting from the internal NVMe.

## Status

Tested on an SQ1, last updated December 2026.

| Area | Status |
|---|---|
| Boot from USB and internal NVMe, GRUB with the device tree | Works |
| Display and GPU acceleration, battery status, Type Cover keyboard and touchpad | Works |
| Screen brightness | Works. With kernel-spx 6.18.3-22 or later the lowest setting keeps the screen dimly lit (1 % backlight) instead of turning it off |
| WiFi | Works |
| Touchscreen | Single-touch works out of the box. Multitouch and pen need [iptsd](https://github.com/linux-surface/iptsd): run `tools/setup-touch.sh` (testing). See [Touch and pen](docs/hardware/Touch-and-pen.md) |
| Bluetooth | Works with `surface-pro-x-support` 1.7 or later, which gives the controller an address at boot (see [Troubleshooting](docs/Troubleshooting.md)) |
| Audio | Speakers work (experimental): kernel-spx 6.18.3-9 and `surface-pro-x-support` 1.9; the DSP is still started by hand. See [Audio](docs/hardware/Audio.md) |
| Screen rotation (accelerometer) | Works with kernel-spx 6.18.3-7 or later and `tools/setup-sensors.sh`. With KDE's "Only when in tablet mode", kernel-spx 6.18.3-15 or later keeps it from rotating when the Surface is turned upright in laptop position, and keeps it rotating when it's turned upright as a tablet. See [Sensors](docs/hardware/Sensors.md) |
| Compass | Works on its own, but not together with the accelerometer yet |
| Lid switch (closing the Type Cover) | Testing: kernel-spx 6.18.3-8 or later (device tree patch 0006) |
| Ambient light | The sensor reads correctly (TCS3430 driver, patch 0010), but sleep hangs while the driver is loaded, so `surface-pro-x-support` 1.15 blacklists it. To use it anyway and give up sleep: `sudo touch /etc/modprobe.d/surface-pro-x-tcs3430.conf`. See the [Roadmap](docs/Roadmap.md) |
| External displays (USB-C to HDMI/DisplayPort) | Works with kernel-spx 6.18.3-16 or later, both ports. Through a hub that keeps USB 3 (most do), the display gets two DisplayPort lanes, which is enough for 3440x1440 at 60 Hz. Audio on the display: not working yet (the audio DSP doesn't start its DisplayPort output). See [USB-C and DisplayPort](docs/development/USB-C-and-DisplayPort.md) |
| Power profiles (KDE's Power Save, Balanced, Performance) | With `surface-pro-x-support` 1.21: Power Save caps the fast cores and the GPU, Balanced on battery drops the fast cores' top clocks, Performance lets clocks follow the load. See [Power profiles](docs/hardware/Power.md) |
| Proximity | Not working yet |
| Cameras, LTE | Not working yet. See [Hardware findings](docs/development/Hardware-findings.md) |
| GTK 4 apps (GNOME apps, Flatpaks) | Can draw with corrupted, displaced tiles (GTK's Vulkan renderer, turnip on the Adreno 680). Lambda Manager's Kit controls has a switch for all Flatpak apps; per app: `GSK_RENDERER=ngl <app>` or `TU_DEBUG=sysmem`. Kernel 6.18.3-35 has a likely fix (GMEM range), not yet tested. See [Hardware findings](docs/development/Hardware-findings.md). |
| GPU monitoring | Plasma's System Monitor and btop only know PCI graphics cards, so they show no GPU. Lambda Manager 0.7 or later (built with `libksysguard-devel`) adds a plugin that shows the Adreno GPU's usage, clock and temperature in System Monitor and the sensor widgets; its Performance page shows the GPU load too. btop still shows none. |
| Hardware video decoding | Experimental (kernel 6.18.3-31 or later): `sudo modprobe -r venus_core && sudo modprobe venus_core sc8180x_experimental=1` makes the video core decode H.264 and VP8 (720p at about 190 fps). VP9 hangs and HEVC and MPEG-2 are untested. While loaded, the driver keeps the core powered; support 1.29 unloads it around sleep and loads it again after. To load it at every boot: `echo 'options venus_core sc8180x_experimental=1' \| sudo tee /etc/modprobe.d/surface-pro-x-video.conf`. Players don't use it yet; `tools/video-test.sh` tests it. |
| Known issue | The screen sometimes stays black after boot (display handover). Hold the power button to restart. |

## Getting started

The full guides are in the **[wiki](https://github.com/Aurora-StFM/surface-pro-x-fedora/wiki)**,
which is generated from [`docs/`](docs/Home.md) in this repository.

1. **[Build](docs/Building.md)** the packages and the USB image on a Fedora PC
   (or [on Windows with WSL](docs/Building-on-Windows.md)). About 50 GB of
   disk space and a 16 GB USB drive.
2. **[Install](docs/Installation.md)** next to Windows or on the whole drive: prepare Windows, boot
   from USB, run the installer.
3. **[Set up the hardware](docs/hardware/README.md)** that needs more than the
   base install: touch and pen, sensors, audio.

Later: [Updating](docs/Updating.md), [Troubleshooting](docs/Troubleshooting.md),
and [How the kit works](docs/How-the-kit-works.md).

## Repository layout

```
build.sh                  entry point: deps, kernel, firmware, support, image, all
config.env                pinned versions (kernel commit, configs, firmware, Fedora release)
kernel/                   builds the kernel as kernel-spx; patches/ are applied before building
firmware/                 packages the firmware as surface-pro-x-firmware
support/                  surface-pro-x-support: boot-entry plugin, initramfs settings, rmtfs fix,
                          services, the surface-pro-x-install installer and surface-pro-x-diag
image/build-image.sh      downloads and verifies the Fedora KDE image and installs the packages
tools/                    setup scripts run on the Surface (touch, sensors, audio)
windows/                  Collect-SurfaceProXInfo.ps1: device, ACPI and driver export from Windows
docs/                     wiki source: building, installation, hardware, roadmap, development notes
AGENTS.md                 guidance for AI coding agents and contributors (CLAUDE.md points to it)
```

## Roadmap

The details and priorities are in the [Roadmap](docs/Roadmap.md).

- [x] Boot, display and GPU, WiFi, Bluetooth, battery, Type Cover
- [x] Installer: next to Windows (dual boot) or on the whole drive
- [x] Touch and pen (iptsd), lid switch
- [x] Speakers, sleep with audio running
- [x] Screen rotation (accelerometer)
- [ ] Ambient light sensor without breaking sleep
- [x] Rotation only in tablet mode, sensors restart after sleep
- [ ] Smaller kernels on `/boot`
- [ ] Widevine and FEX setup in the kit
- [ ] Proximity sensor, compass together with the accelerometer
- [ ] Audio DSP at boot, microphones (in testing)
- [ ] Cameras, LTE
- [ ] [Atomic images built for this hardware](https://github.com/Aurora-StFM/bowshock)
- [ ] [Helper app](https://github.com/Aurora-StFM/lambda-manager) for the Surface's quirks and the Surface Pen

## License

The scripts, spec files and integration files are MIT licensed (see `LICENSE`). The kernel patches in `kernel/patches/` and `kernel/debug-patches/` change the Linux kernel and are GPL-2.0, like the kernel. No firmware files are included in this repository. `./build.sh firmware` downloads them from the linux-surface firmware repository, or takes them from your own Windows install with `--from-dir`, when you build. The firmware belongs to Microsoft and Qualcomm.

## Credits

This kit mainly packages other people's work: Maximilian Luz (qzed) and the [linux-surface](https://github.com/linux-surface) contributors for the Surface Pro X kernel, device tree, firmware tooling and documentation, and the [linux-msm](https://github.com/linux-msm) project for rmtfs and tqftpserv. The firmware files belong to Microsoft and Qualcomm; build the firmware package only for a device you own.

Several kernel fixes come from [Googlebook OS for the Surface Pro X](https://github.com/lhf1a/googlebookos_surface_pro_x) (lhf1a and contributors), an Android 17 port with its own 6.18 kernel. Its sleep (s2idle) fixes for the SC8180X are kernel patches 0023-0028 here, its display clock and GPU bandwidth fixes are 0029-0030, the microphone bias (0031) and the video core's resources (0032-0033) come from its findings, and it brought two GPU fixes (0042 by Val Packett, and 0043); each patch names the patch it was taken from. Their kernel patches are GPL-2.0, like ours. See [Hardware findings](docs/development/Hardware-findings.md) for what each one does.

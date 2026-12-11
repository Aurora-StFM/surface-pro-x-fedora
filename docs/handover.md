# Handover: Fedora KDE on the Surface Pro X

Context for continuing this project in a new chat. Attach this file and the
kit (or give the chat access to the GitHub repo) and say what to work on next.

## Setup

- **Device:** Microsoft Surface Pro X, SQ1 (SC8180X), Adreno 680. Fedora 44 KDE
  (Plasma 6.7.5) on its own NVMe, dual-boot with Windows. User `spx`,
  hostname `fedoraARM64`.
- **Build PC:** Fedora x86 laptop (Ubuntu distrobox available). The kit is
  cloned at `~/surface-pro-x-fedora`; see `docs/build-and-update.md`.
- **Repo:** github.com/Aurora-StFM/surface-pro-x-fedora. Commits as
  `Aurora-StFM <84717132+Aurora-StFM@users.noreply.github.com>`.
- **Kit:** `build.sh deps|kernel|support|firmware|image`. Kernel is
  linux-surface/kernel at commit `3d83d8ff8b3c` (6.18.3), patches in
  `kernel/patches/` applied with `git apply` by `kernel/build-kernel.sh`,
  extra config in `kernel/fedora.config`, package release in `config.env`
  (`KERNEL_PKG_RELEASE`). Device tree: `arch/arm64/boot/dts/qcom/sc8180x-surface-pro-x.dts`.
  Support package: `support/surface-pro-x-support.spec`, files in `support/files/`.
- **Working style:** the user runs commands on the Surface and pastes output.
  Give copy-paste blocks; scripts are delivered as files (remind `chmod +x`).
  Avoid `timeout` around commands that prompt for sudo (it locked the terminal).

## Versions

| Package | In the kit | Installed on the Surface (11 Dec 2026) |
|---|---|---|
| kernel-spx | 6.18.3-13 | 6.18.3-13 (running) and -12 |
| surface-pro-x-support | 1.15 | 1.13 (1.14/1.15 built but not installed yet) |

/boot was full on the Surface: generic 168 MB initramfs per kernel plus every
device tree copied to /boot (79 MB per kernel). Old kernels removed and the
extra device trees deleted by hand; support 1.15 trims them automatically.

## Kernel patches

0001 audio DT (WCD9340, WSA881x) · 0002/0003 SLIMbus width parameters ·
0004 SLPI sensor DSP · 0005 spi-hid wait for ready · 0006 lid switch DT ·
0007 pinctrl wakeirq dual-edge errata · 0008 WCD934x smart boost clock bit ·
0009 slim-ngd teardown deadlock on ADSP stop · 0010 TCS3430 light sensor
driver + DT compatible `ams,tcs3430` (-13: `sleep_skip` test switch,
lux_coef default 27400).

## Status

- **Works:** boot, display/GPU, WiFi, Bluetooth (support 1.7+), battery,
  keyboard/touchpad, touch + pen via iptsd (support package integration),
  lid switch, speakers (correct level), sleep with audio running (support
  1.12 service), touch after sleep (1.13), accelerometer rotation (SLPI +
  hexagonrpcd + libssc + iio-sensor-proxy in /usr/local via
  `tools/setup-sensors.sh`), Spotify in Firefox (Widevine), FEX for x86 apps.
- **Audio still started by hand** after boot: `~/start-audio.sh`
  (tools/start-audio.sh). The user wants to wait with autostart.
- **GTK4 apps:** turnip GMEM corruption; per-app `GSK_RENDERER=ngl` (e.g.
  Riff flatpak override). System-wide variant was removed (suspected of
  breaking playback). Vesktop glitches remain (only --disable-gpu-compositing
  helps, too slow).

## Open work

The prioritised list is in [`roadmap.md`](roadmap.md). Most recent work:

- **Light sensor vs. sleep.** With `tcs3430` loaded, sleep hangs (screen and
  backlight off, Type Cover stays in standby, only the power button helps),
  also with `pm_test=devices` and with kernel -13's `sleep_skip=3` (driver's
  suspend/resume steps skipped) and automatic brightness off. Unloaded:
  sleep works. Blacklisted in support 1.15 until solved; ideas in the roadmap.
- **Plasma Mobile** was installed once; its leftover config in `~/.config`
  hid the desktop's "Only when in tablet mode" auto-rotate option. Removed,
  the option is back. Rotation in laptop position remains (KWin tablet mode
  at login, see the roadmap).

## Key findings to remember

Details are in `docs/hardware-findings.md`. In short:

- Speaker level: WCD934x boost clock bit (0008) and PipeWire using S24 on a
  16-bit SLIMbus path (WirePlumber rule forces S16LE).
- Silent playback: phantom headphone jack in UCM, and Fedora's muted
  "Multimedia" role sink.
- Sleep: systemd-sleep freezes user.slice before running system-sleep
  hooks, so audio teardown must run in a service before sleep.target. The
  ADSP restart needs an msm-snd-sdm845 unbind/bind to reassemble the card.
- Touch: spi-hid powers down on last close; iptsd holder service waits for
  `ready`; LIBINPUT_IGNORE_DEVICE on the native single-touch devices.

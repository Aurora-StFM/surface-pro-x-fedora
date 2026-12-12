# Handover

The current state of the maintainer's Surface Pro X install and the most
recent work, for picking things up in a new session. Read
[`AGENTS.md`](../../AGENTS.md) first for how the kit is built and how to work
on it; the to-do list is the [Roadmap](../Roadmap.md).

## Setup

- **Device:** Microsoft Surface Pro X, SQ1 (SC8180X), Adreno 680. Fedora 44 KDE
  (Plasma 6.7.5) on its own NVMe, dual-boot with Windows. User `spx`,
  hostname `fedoraARM64`. `/boot` is the installer's 1 GiB ext4 partition.
- **Build PC:** Fedora x86 laptop (Ubuntu distrobox available), kit cloned at
  `~/surface-pro-x-fedora`; see [Updating](../Updating.md).

## Versions

| Package | In the kit | Installed on the Surface (11 Dec 2026) |
|---|---|---|
| kernel-spx | 6.18.3-18 (patches 0013-0015: DP mode filter, HBR3, DP audio) | 6.18.3-16 (external displays work) |
| surface-pro-x-support | 1.16 (UCM device for DP audio) | 1.13 (1.14/1.15 built but not installed yet) |

/boot was full on the Surface: generic 168 MB initramfs per kernel plus every
device tree copied to /boot (79 MB per kernel). Old kernels removed and the
extra device trees deleted by hand; support 1.15 trims them automatically.

## Kernel patches

0001 audio DT (WCD9340, WSA881x) · 0002/0003 SLIMbus width parameters ·
0004 SLPI sensor DSP · 0005 spi-hid wait for ready · 0006 lid switch DT ·
0007 pinctrl wakeirq dual-edge errata · 0008 WCD934x smart boost clock bit ·
0009 slim-ngd teardown deadlock on ADSP stop · 0010 TCS3430 light sensor
driver + DT compatible `ams,tcs3430` (-13: `sleep_skip` test switch,
lux_coef default 27400) · 0011 tabletsw: KIP "book" state keeps the previous mode.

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

The prioritised list is in [Roadmap](../Roadmap.md). Most recent work:

- **Light sensor vs. sleep.** With `tcs3430` loaded, sleep hangs (screen and
  backlight off, Type Cover stays in standby, only the power button helps),
  also with `pm_test=devices` and with kernel -13's `sleep_skip=3` (driver's
  suspend/resume steps skipped) and automatic brightness off. Unloaded:
  sleep works. Blacklisted in support 1.15 until solved; ideas in the roadmap.
- **Plasma Mobile** was installed once; its leftover config in `~/.config`
  hid the desktop's "Only when in tablet mode" auto-rotate option. Removed.
- **Rotation in laptop position:** the cover switch driver reports tablet
  mode for the KIP "book" state, which the Surface sends whenever it's turned
  upright with the cover in laptop position (read with `cat
  /sys/bus/surface_aggregator/devices/*/state`: `laptop`, `book`,
  `folded-back`). It's also reported when the Surface is turned upright
  as a tablet (`folded-back` → `book`). Patch 0011 (kernel -15) makes book
  keep the previous mode; -14's "book is laptop" snapped tablets back.
- **Sensors after sleep:** the SLPI crashes on resume, `hexagonrpcd` exits
  cleanly and `spx-sensors.service` (Restart=on-failure) stayed down, so
  iio-sensor-proxy had no accelerometer and KDE hid the auto-rotate option.
  Now Restart=always.
- **iio-sensor-proxy at 100% CPU and SIGSEGV** after boot (solved 12 Dec
  2026, patches built and confirmed on the Surface): libssc's sync
  wait spun (`g_main_context_iteration(..., FALSE)`) while the DSP was slow,
  KWin's ClaimAccelerometer timed out and it re-claimed, the nested D-Bus
  call opened the same sensor again inside the first open, and libssc's
  single `report_id` was overwritten, leaving a handler with a freed context
  (crash at `libssc-sensor.c:371`). Fixed by the patches in `tools/patches/`
  (applied by `setup-sensors.sh`, `--rebuild` to reinstall).
- **Auto-rotate setting missing after boot** (solved 12 Dec 2026): KDE shows
  it only if KWin's orientation sensor is "available". iio-sensor-proxy owns
  its bus name before finding sensors (libssc's sync calls run the main
  loop meanwhile), KWin reads `HasAccelerometer` = false then, and
  iio-sensor-proxy only sends PropertiesChanged to clients that claimed a
  sensor. `tools/patches/iio-sensor-proxy/0002` broadcasts the Has*
  properties.

## Key findings to remember

Details are in [Hardware findings](Hardware-findings.md). In short:

- Speaker level: WCD934x boost clock bit (0008) and PipeWire using S24 on a
  16-bit SLIMbus path (WirePlumber rule forces S16LE).
- Silent playback: phantom headphone jack in UCM, and Fedora's muted
  "Multimedia" role sink.
- Sleep: systemd-sleep freezes user.slice before running system-sleep
  hooks, so audio teardown must run in a service before sleep.target. The
  ADSP restart needs an msm-snd-sdm845 unbind/bind to reassemble the card.
- Touch: spi-hid powers down on last close; iptsd holder service waits for
  `ready`; LIBINPUT_IGNORE_DEVICE on the native single-touch devices.

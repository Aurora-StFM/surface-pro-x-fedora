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
- **Smaller kernels on /boot.** The installer makes a 1 GiB `/boot`. Each
  kernel's initramfs is 168 MB because it's built generic (`hostonly="no"`),
  so the same system boots from USB and from the internal drive. After
  installing to the internal drive, a host-only initramfs would be several
  times smaller. (The other half of the problem, all device trees being
  copied to `/boot`, is fixed in support 1.15.) Support 1.26 leaves out the
  AMD and NVIDIA graphics drivers and their firmware, which were over
  100 MB of the image (now 41 MB), but the build time barely changed.
  Profiling found the cause: dracut's helper searches `/lib64` and
  `/usr/lib64` for the dynamic loader, which lives in `/usr/lib` on 64-bit
  Arm, and opens every library there on each miss (6.5 of the 11 minutes).
  Support 1.27 adds a link to the loader in `/usr/lib64`, compresses with
  zstd level 3 and drops the FIPS modules. Worth reporting to dracut.

## Kit: steps that are still manual

- **Widevine** (Spotify and other DRM video in Firefox): set up by hand with
  AsahiLinux's widevine-installer. Add it to the README or a `tools/` script.
- **FEX** (x86 apps): `dnf install fex-emu fex-emu-utils`, removing
  `qemu-user-static` and `binfmt-dispatcher`, and `~/.fex-emu/Config.json`
  with the GL and Vulkan thunks. Turn this into `tools/setup-fex.sh`.
- **Done: GTK 4 and Vesktop rendering** fixed by kernel -35 (patches
  0042-0043, GMEM range and UBWC bank bit). Left over: take the
  `GSK_RENDERER=ngl` switch out of Lambda Manager (or mark it as no longer
  needed), and don't ship it in the atomic image.
- **Video core restarts:** at EL1 the firmware boots only once per
  power-on (TrustZone's second start never runs it). Googlebook OS restarts
  it by booting Linux at EL2 and starting the firmware directly. EL2 boot is
  a larger project (it also brings KVM); see Hardware findings.
- **Fresh install test:** build an image from the current kit (Fedora 45 is
  out) and follow the README from scratch on the Surface; every extra step
  needed is a bug in the kit.

## Hardware and features not working yet

- **Proximity sensor** (ADUX1080, behind the sensor DSP).
- **Compass together with the accelerometer:** with both enabled, the
  accelerometer stops delivering data.
- **Audio:**
  - **speakers sometimes start popping rapidly:** likely fixed in kernel
    -21 (patch 0021), to be confirmed. The codec's headset detection ran on
    the missing headphone jack and reported play/pause presses while the
    speakers were on, so players paused and resumed over and over, and each
    start and stop of the speaker path pops. If it still happens, capture
    with `tools/audio-pop-capture.sh`; there's no speaker protection.
  - **one speaker silent after the DSP starts** (seen 13 Dec 2026, right
    speaker): both amplifiers are attached, but SoundWire reads and writes to
    them fail while the first stream starts (`trf on Slave N failed:-5`,
    `Failed to change PA gain`, `DPN_PortCtrl register write failed`), so an
    amplifier misses part of its setup. Restarting the DSP fixed it. Lost
    writes may also explain the popping; capture with
    `tools/audio-pop-capture.sh` (it dumps the amplifiers' registers) before
    restarting. The `slim-ngd: QMI wait timeout` after each DSP start is
    harmless: the controller's start-up work is queued by both the SSR and
    the PDR notification, the first run uses up the QMI "service up"
    completion and enables the controller, and the second waits a second for
    a completion that doesn't come again.
  - start the audio DSP automatically at boot (deliberately on hold for now)
  - microphones: route and bias in kernel -25 and support 1.25, to be
    confirmed on the device
  - the phantom headphone jack (the codec reports a plug; MBHC)
  - "Memory_map_regions failed" on the first stream after the DSP starts
  - pause/play spam to media players when PipeWire starts (low priority)
- **Sensor DSP crash:** the SLPI's `sensor_process` sometimes crashes,
  reliably right after waking from sleep. The DSP restarts itself, and since
  this kit's `tools/setup-sensors.sh` change, `spx-sensors.service` restarts
  `hexagonrpcd` and iio-sensor-proxy after it, so rotation comes back. The
  crash itself is still open.
- **Spotify x86 under FEX:** shows "Page Unresponsive"; try `--no-sandbox
  --no-zygote`, then a launcher and menu entry.
- **Long sleeps hang:** kernel -23 adds six s2idle fixes from Googlebook OS
  for the Surface Pro X (patches 0023-0028, see Hardware findings); to be
  tested overnight with `tools/sleep-log.sh` installed. Earlier notes:
  After hours asleep the Surface doesn't wake (black
  screen, Type Cover unpowered, only holding the power button helps); short
  sleeps work. It happened before kernel -16 too. The journal stops at
  `PM: suspend entry`, so `tools/sleep-log.sh` logs each sleep and wake-up
  (wakeup interrupt, wakeup sources, sleep counters, battery) to a file that
  survives the forced restart. Also seen on the way into sleep: stopping
  the ADSP floods SLIMbus errors and crashes it, and the SLPI crashes, which
  aborts the first suspend attempt.
- **External displays (DisplayPort over USB-C).** The Surface Pro X has no
  pmic_glink; its embedded controller (SAM) reports USB-C and DisplayPort
  events itself, in target category 0x1b (USC), and Windows translates them
  with `SurfaceUsbCMuxAcpiFilterDriver.sys`. Partly decoded in
  linux-surface/surface-pro-x issue #35. Plan:
  1. ~~record the events with `tools/ssam-usbc-monitor.py`~~ done: layout,
     acknowledgement and sequences in
     [USB-C and DisplayPort](development/USB-C-and-DisplayPort.md)
  2. device tree: enable `mdss_dp0`/`mdss_dp1` and connect them to the
     USB-C QMP PHYs as on the Lenovo Flex 5G. Done in kernel -16 (patch
     0012), works. The SBU lines are switched outside the SoC (no GPIOs in
     the Windows ACPI tables)
  3. a kernel driver that turns the SAM events into Type-C orientation and
     DisplayPort mode on the PHY and hot-plug for the display driver, like
     `pmic_glink_altmode`: `surface_usbc_altmode` in kernel -16 (patch
     0012), works on both ports and in both plug orientations
  4. testing in -17: the mode list only offers modes the link can carry
     (patch 0013), and HBR3 is allowed (patch 0014). Still to do: four
     DisplayPort lanes (pin assignment C) for adapters that don't keep USB
     3, which needs `mode-switch` on the PHYs
  5. audio on the display (patch 0015): the DSP doesn't start its
     DisplayPort port even with a display connected; to research against
     Qualcomm's downstream kernel (see the USB-C page).
     The DSP's legacy interface has one DisplayPort port, so only the
     bottom port gets audio; the top port would need a second DSP port
- **Hardware video decoding.** Video is decoded in software on the CPU; the
  GPU only scales and draws the frames, so its clock stays low during
  playback. Decoding happens on a separate block (the video core at
  0xaa00000, next to `videocc`), and in kernel 6.18 neither the `venus` nor
  the newer `iris` driver supports the SC8180X or its sibling SM8150, and
  `sc8180x.dtsi` has no node for it. That generation's core is Qualcomm's
  first Iris design (HFI "gen 1"); upstream support for the next one (Iris2
  on SM8350/SC8280XP) was still being reviewed in 2026, with playback bugs
  reported on the ThinkPad X13s. So this means writing the platform support
  (clocks, power domains, interconnects and register layout from
  Qualcomm's downstream SM8150 sources) plus the device tree node, and
  the video firmware, which we already have: the `venus-5.2/venus.mbn` the
  firmware package installs is byte for byte the Surface's own
  `qcvss8180.mbn`, and the same file Googlebook OS runs. Googlebook OS has
  working decoding on a Venus driver adapted to this core, but starts the
  core without TrustZone, which needs EL2. TrustZone's standard start (PAS 9)
  works at EL1 (kernel -26), and since kernel -31 the venus driver decodes
  H.264 and VP8 on the hardware (720p at about 190 frames per second), opt-in
  with `venus_core.sc8180x_experimental=1`. Still to do: VP9 (hangs), HEVC
  and MPEG-2 (untested), and restarting the firmware: through TrustZone it
  starts once per boot, so the core stays powered while the driver is
  loaded, also through sleep since kernel -39 (support 1.30 drops the
  unload around sleep). Then playback in browsers
  and video players. See "Video core" in
  [Hardware findings](development/Hardware-findings.md).
- **Cameras** and **LTE**.

## Longer term

- **Atomic image, Aurora-style.** An image-based (bootc/rpm-ostree) system
  for the Surface Pro X, for the stability of atomic updates and rollbacks:
  as close as possible to [Aurora](https://getaurora.dev) (Universal Blue's
  KDE image), including the software it ships, plus this kit's packages.
  Things to work out:
  - **Base.** Aurora's Fedora-based images are x86 only, and Aurora Helium
    LTS, the CentOS-based edition that had arm64 images, has been archived.
    So the plan is an Aurora-like image of our own on Fedora's arm64 Kinoite
    base image, reusing Aurora's build scripts and configuration. Universal
    Blue's `ublue-os/aurora` COPR builds for aarch64; their general
    `ublue-os/packages` COPR has only a few aarch64 builds, so some of Aurora's
    extras will need building for arm64. To check first: whether Universal
    Blue's `base-main` image is published for arm64, which would be a closer
    starting point than plain Kinoite.
  - **Kernel and boot.** `kernel-spx` replaces the stock kernel inside the
    image, with the initramfs built at image build time. The kit's
    kernel-install plugin doesn't run on ostree; ostree adds a `devicetree`
    line to the boot entry itself when a kernel ships one, which needs
    checking with this GRUB setup.
  - **Everything in `/usr/local` and `tools/`** (the sensor stack, the iptsd
    build) has to become proper packages, since `/usr` is read-only.
  - **Files from Windows** (sensor DSP firmware and configuration) can't be in
    a published image; they'd go under `/etc` or `/var` with the firmware
    search path pointed there.
  - **Install:** the dual-boot installer copies the running system today; an
    atomic system would be installed with bootc instead.
- **Power profiles that do something:** done in support 1.21, to be
  confirmed on the Surface; see [Power profiles](hardware/Power.md). Still
  to do: Lambda Manager's Performance page as one Windows-style slider
  (Best battery / Balanced / Best performance), and lowering idle power.
  Since support 1.31 (forced sync_state after 60 s) and kernel -42 (unused
  PCIe power domains off), sleep uses about 0.6 W (was about 1.5 W) and
  screen-off idle 1.2 W, but CX and the AOSS still never sleep. The
  remaining holder is the NVMe's PCIe link, which Linux keeps up through
  s2idle; putting it in L2 like Windows does is the next step. Switching off
  the clocks the firmware leaves running made no measurable difference
  (Dec 2026); see
  [Hardware findings](development/Hardware-findings.md).
  `tools/power-states.py` shows which CPU idle, cluster and AOSS sleep
  states are reached, awake and asleep.
- **Tablet control panel for Plasma: Valance.** Started 29 Dec 2026 as a
  separate widget, [Aurora-StFM/valance-kp](https://github.com/Aurora-StFM/valance-kp),
  so it also works on other devices (the maintainer's PX13 with Bazzite).
  A panel icon opens a large touch popup: brightness and volume sliders,
  audio outputs, tiles for Wi-Fi, Bluetooth, airplane mode, rotation lock,
  on-screen keyboard, power profile, night light, dark mode, do not disturb
  and screenshot, the battery and media controls. Plain QML over D-Bus
  (Plasma 6.4+), installed per user with `./install.sh`. Still to do: try
  it on both devices, an RPM for the kit and bowshock, perhaps a swipe from
  the screen edge to open it.
- **GNOME performance.** GNOME felt slow in a short try on the Surface
  (29 Dec 2026), while Plasma runs well. Worth finding out why before
  bowshock's GNOME variant: compare frame times and CPU/GPU load with
  Plasma on the same tasks, check which renderer Mutter and GTK use on the
  Adreno GPU (and that it isn't falling back to software rendering), and
  look at known Mutter issues on Qualcomm/freedreno.
- **DriftWood on-screen keyboard** (on the back burner since 29 Dec 2026).
  An AOSP-style keyboard for Plasma in its own repository,
  [Aurora-StFM/DriftWood](https://github.com/Aurora-StFM/DriftWood): AOSP's
  suggestion engine and tablet layout in Plasma's colours, autocorrect with
  undo, typing in Norwegian and English at once, split mode in landscape
  and a tenkeyless terminal mode with real Ctrl/Alt keys. Works on the
  Surface. Still to do: an RPM (and bowshock), going back into a word to
  correct it, learning new words, sound and vibration feedback, and the
  GNOME version (an IBus engine with a Shell extension).
- **Lambda Manager.** A settings and status app for the Surface Pro X, laid
  out like Microsoft's Surface app on Windows, plus the kit's own controls
  (in the spirit of ROG Control Center for ASUS laptops). Started 13 Dec 2026
  in its own repository,
  [Aurora-StFM/lambda-manager](https://github.com/Aurora-StFM/lambda-manager)
  (C++, Kirigami): Device, Battery, Performance (power profile, the EC's
  power mode, live clocks), Pen (Bluetooth status, battery, pairing,
  top-button commands through `lambda-manager-pen`) and Kit controls, with a
  KAuth root helper. The pen's keyboard device goes away while the pen
  sleeps (BlueZ only keeps disconnected keyboards; the Slim Pen's appearance
  0x03c7 isn't one, so `UserspaceHID=persist` doesn't help); opening it the
  moment it appears catches the press that wakes the pen. Still to do:
  - **Device:** model, serial number, UEFI, SAM and Type Cover firmware
    versions, kit package versions; export a diagnostics report
    (`surface-pro-x-diag`)
  - **Battery:** charge, health (full vs design capacity, cycle count),
    charging state, and a charge limit if the EC exposes one (Windows'
    "Battery limit"/Smart Charging; to be found)
  - **Pen,** modelled on
    [px13-sa205h-linux](https://github.com/gonzalezerik/px13-sa205h-linux)
    (the ASUS Pen 3.0 on the ProArt PX13): a small user daemon plus a tray
    icon and the settings page
    - **touch-to-pair:** the Surface Pro X digitizer (spi-hid 045E:0996)
      has an older form of the collection (usage page 0xFFF4): feature 0x56
      host address as in the current spec, input 0x54 (4-byte vendor field,
      pen address, address type), output 0x55 with an 8-byte key (16 bytes
      in the current spec), no capability report. To try on the device.
      Original plan: Microsoft's *Seamless Pairing for Windows Pens*,
      done through vendor reports on the digitizer (register the host's
      Bluetooth address, get the pen's address when it touches the screen,
      hand over a pairing key, pair when the pen advertises). The PX13
      project does it with stock BlueZ; Linux can't pair out-of-band, so it
      uses passkey 0, which an eavesdropper at that moment could break. To
      check first: whether the Surface Pro X digitizer (spi-hid, iptsd) has
      the pairing collection. Fallback: pair from the app while the top
      button is held until the light flashes white
    - **battery:** the pen's Bluetooth battery level, in the tray and the
      app, with notes when it's low, charging in the keyboard tray or picked
      up again
    - **top button:** single, double and long press (the pen sends Win+F20,
      Win+F19 and Win+F18 over Bluetooth) each run a chosen command. The
      daemon grabs the pen's Bluetooth keyboard so those keys never reach
      the desktop (prior art: qzed's linux-surface-pen-button-remap)
    - **pressure curve and side button:** KDE's drawing tablet settings,
      linked from the app
    - no haptics: Microsoft lists no Slim Pen 2 haptics on the Surface Pro X
  - **Display:** colour profiles (sRGB/vivid, like the Surface app), through
    KWin
  - **Audio:** speaker sound presets (PipeWire filter chain), audio DSP state
    and restart
  - **Performance:** power mode, driving whatever the power profile check
    (`tools/power-profile-check.sh`) shows actually works: the EC's
    performance mode, CPU and GPU frequency limits
  - **Kit controls:** restart the pieces that need it (audio DSP, sensors,
    touch/iptsd) and show their state; switches for the kit's options (book
    posture as tablet mode, the light sensor driver)
  - Probably Qt/Kirigami to fit KDE, with a small polkit-authorised helper for
    the actions that need root. KDE's own drawing tablet settings may already
    cover part of the pen button mapping. Ships in the support package, and
    in the atomic image later.

## Recently done

- Sensor stack (confirmed on the Surface, December 2026): iio-sensor-proxy
  no longer spins at 100% CPU after boot or
  crashes when KWin re-claims the accelerometer. Fixes in libssc (blocking
  wait, one open at a time) and iio-sensor-proxy's SSC accelerometer driver
  (no nested open/close), applied by `tools/setup-sensors.sh` from
  `tools/patches/`; `--rebuild` reinstalls without the Windows files.
  iio-sensor-proxy also restarts after a crash, and announces the sensors it
  finds to everyone, so KDE's auto-rotate setting no longer needs a re-login
  after boot. Worth reporting upstream.

- Kernel-spx 6.18.3-15: the Type Cover's "book" state keeps the previous
  mode. The Surface reports "book" whenever it's turned upright, from laptop
  as well as from tablet use; counting it as tablet mode rotated the screen
  in laptop use (before -14), counting it as laptop mode snapped tablets back
  to landscape (-14). (The earlier suspicion, KWin guessing tablet mode at
  login, was wrong.)
- `tools/setup-sensors.sh`: `spx-sensors.service` restarts after the sensor
  DSP crashes on resume, instead of staying stopped until a reboot.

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

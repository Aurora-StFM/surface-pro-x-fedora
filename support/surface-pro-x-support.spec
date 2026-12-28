Name:           surface-pro-x-support
Version:        1.33
Release:        1
Summary:        Fedora integration for the Microsoft Surface Pro X
License:        MIT
BuildArch:      noarch
Source1:        95-surface-pro-x.install
Source2:        90-surface-pro-x.conf.dracut
Source3:        rmtfs-surface-pro-x.conf
Source4:        rmtfs-prepare
Source5:        65-surface-pro-x-rmtfs.rules
Source6:        50-surface-pro-x.preset
Source7:        surface-pro-x-install
Source8:        surface-pro-x-diag
Source9:        SurfaceProX.conf
Source10:       HiFi.conf
Source11:       66-surface-pro-x-audio.rules
Source12:       surface-pro-x-bt-address
Source13:       surface-pro-x-bt-address.service
Source14:       67-surface-pro-x-bluetooth.rules
Source15:       68-surface-pro-x-touch.rules
Source16:       surface-pro-x-touch
Source17:       surface-pro-x-touch@.service
Source18:       51-surface-pro-x-audio.conf
Source19:       surface-pro-x-audio-sleep
Source20:       surface-pro-x-audio-sleep.service
Source21:       surface-pro-x-touch-resume.service
Source22:       surface-pro-x-tcs3430.conf
Source23:       tuned-powersave.conf
Source24:       tuned-balanced-battery.conf
Source25:       tuned-balanced.conf
Source26:       tuned-throughput-performance.conf

Requires:       systemd-udev
Requires:       dracut
Requires:       rmtfs
Requires:       tqftpserv
Requires:       btrfs-progs
Requires:       efibootmgr
Requires:       util-linux
Requires:       dosfstools
Requires:       e2fsprogs
Requires:       alsa-ucm
Requires:       bluez
# Touch and pen processing. Not in Fedora's repositories everywhere, so a soft
# dependency; tools/setup-touch.sh builds it when dnf has none.
Recommends:     iptsd

%description
Glue that makes Fedora boot and run on the Surface Pro X with kernel-spx:
- kernel-install plugin that adds the Surface Pro X device tree and the
  required kernel arguments (efi=novamap clk_ignore_unused) to boot entries
- dracut settings for a generic initramfs (USB and NVMe boot)
- rmtfs override that serves dummy EFS files to the modem (needed for WiFi)
- presets enabling rmtfs and tqftpserv
- surface-pro-x-install, which copies a USB-booted system next to Windows
- surface-pro-x-diag, which collects hardware diagnostics for bring-up work
- ALSA UCM profile for the speakers and headset jack (experimental)
- Bluetooth address setup for the WCN3998 controller, which has none of its own
- pulls in iptsd for multitouch and pen input (when available)

%prep

%build

%install
install -Dm0755 %{SOURCE1} %{buildroot}/usr/lib/kernel/install.d/95-surface-pro-x.install
install -Dm0644 %{SOURCE2} %{buildroot}/usr/lib/dracut/dracut.conf.d/90-surface-pro-x.conf
install -Dm0644 %{SOURCE3} %{buildroot}/usr/lib/systemd/system/rmtfs.service.d/90-surface-pro-x.conf
install -Dm0755 %{SOURCE4} %{buildroot}/usr/libexec/surface-pro-x/rmtfs-prepare
install -Dm0644 %{SOURCE5} %{buildroot}/usr/lib/udev/rules.d/65-surface-pro-x-rmtfs.rules
install -Dm0644 %{SOURCE11} %{buildroot}/usr/lib/udev/rules.d/66-surface-pro-x-audio.rules
install -Dm0755 %{SOURCE12} %{buildroot}/usr/libexec/surface-pro-x/surface-pro-x-bt-address
install -Dm0644 %{SOURCE13} %{buildroot}/usr/lib/systemd/system/surface-pro-x-bt-address.service
install -Dm0644 %{SOURCE14} %{buildroot}/usr/lib/udev/rules.d/67-surface-pro-x-bluetooth.rules
install -Dm0644 %{SOURCE15} %{buildroot}/usr/lib/udev/rules.d/68-surface-pro-x-touch.rules
install -Dm0755 %{SOURCE16} %{buildroot}/usr/libexec/surface-pro-x/surface-pro-x-touch
install -Dm0644 %{SOURCE17} %{buildroot}/usr/lib/systemd/system/surface-pro-x-touch@.service
install -Dm0644 %{SOURCE18} %{buildroot}/usr/share/wireplumber/wireplumber.conf.d/51-surface-pro-x-audio.conf
install -Dm0755 %{SOURCE19} %{buildroot}/usr/libexec/surface-pro-x/surface-pro-x-audio-sleep
install -Dm0644 %{SOURCE20} %{buildroot}/usr/lib/systemd/system/surface-pro-x-audio-sleep.service
mkdir -p %{buildroot}/usr/lib/systemd/system/sleep.target.wants
ln -s ../surface-pro-x-audio-sleep.service %{buildroot}/usr/lib/systemd/system/sleep.target.wants/surface-pro-x-audio-sleep.service
install -Dm0644 %{SOURCE21} %{buildroot}/usr/lib/systemd/system/surface-pro-x-touch-resume.service
ln -s ../surface-pro-x-touch-resume.service %{buildroot}/usr/lib/systemd/system/sleep.target.wants/surface-pro-x-touch-resume.service
install -Dm0644 %{SOURCE6} %{buildroot}/usr/lib/systemd/system-preset/50-surface-pro-x.preset
install -Dm0644 %{SOURCE22} %{buildroot}/usr/lib/modprobe.d/surface-pro-x-tcs3430.conf
# Surface versions of the tuned profiles KDE's power slider uses (through
# tuned-ppd); each includes Fedora's profile of the same name.
install -Dm0644 %{SOURCE23} %{buildroot}/etc/tuned/profiles/powersave/tuned.conf
install -Dm0644 %{SOURCE24} %{buildroot}/etc/tuned/profiles/balanced-battery/tuned.conf
install -Dm0644 %{SOURCE25} %{buildroot}/etc/tuned/profiles/balanced/tuned.conf
install -Dm0644 %{SOURCE26} %{buildroot}/etc/tuned/profiles/throughput-performance/tuned.conf
install -Dm0755 %{SOURCE7} %{buildroot}/usr/sbin/surface-pro-x-install
install -Dm0755 %{SOURCE8} %{buildroot}/usr/sbin/surface-pro-x-diag
mkdir -p %{buildroot}/var/lib/rmtfs
install -Dm0644 %{SOURCE9} %{buildroot}/usr/share/alsa/ucm2/Microsoft/SurfaceProX/SurfaceProX.conf
install -Dm0644 %{SOURCE10} %{buildroot}/usr/share/alsa/ucm2/Microsoft/SurfaceProX/HiFi.conf
# The card's driver is "sdm845"; UCM falls back to conf.d/<driver>/<driver>.conf.
mkdir -p %{buildroot}/usr/share/alsa/ucm2/conf.d/sdm845
ln -s ../../Microsoft/SurfaceProX/SurfaceProX.conf %{buildroot}/usr/share/alsa/ucm2/conf.d/sdm845/sdm845.conf

%post
# dracut's helper looks up the dynamic loader (ld-linux-aarch64.so.1, which
# every program needs) by name in /lib64 and /usr/lib64 before /usr/lib, where
# it lives on 64-bit Arm. When a name isn't there, it opens every library in
# the directory to compare sonames: about 0.85 s per directory on the Surface,
# for each of the ~500 times it resolves the loader, 6.5 minutes per image.
# A link with the loader's name in /usr/lib64 makes the first lookup succeed.
# (On x86_64 the loader is in /lib64, so this doesn't happen there.)
if [ ! -e /usr/lib64/ld-linux-aarch64.so.1 ] && [ -e /usr/lib/ld-linux-aarch64.so.1 ]; then
    ln -s ../lib/ld-linux-aarch64.so.1 /usr/lib64/ld-linux-aarch64.so.1 || :
fi

# Rebuild the initramfs of installed kernels only when our dracut settings
# changed since the last rebuild. Each rebuild takes minutes on the Surface,
# and most updates of this package don't touch the dracut settings. A new
# kernel gets its own initramfs from kernel-install, with the current
# settings, either way.
conf=/usr/lib/dracut/dracut.conf.d/90-surface-pro-x.conf
stamp=/var/lib/surface-pro-x/dracut-conf.sha256
sum=$(sha256sum "$conf" 2>/dev/null | cut -d' ' -f1)
if [ -n "$sum" ] && [ "$sum" != "$(cat "$stamp" 2>/dev/null)" ]; then
    for k in /usr/lib/modules/*.spx.*; do
        [ -d "$k" ] && dracut -f --kver "$(basename "$k")" >/dev/null 2>&1 || :
    done
    mkdir -p "$(dirname "$stamp")"
    echo "$sum" > "$stamp"
fi
# Bring the boot entries of installed kernels up to date with the kernel
# arguments this version needs (the plugin only adds what's missing).
for k in /usr/lib/modules/*.spx.*; do
    [ -d "$k" ] && /usr/lib/kernel/install.d/95-surface-pro-x.install add "$(basename "$k")" >/dev/null 2>&1 || :
done
if [ $1 -eq 1 ]; then
    systemctl --no-reload preset rmtfs.service tqftpserv.service >/dev/null 2>&1 || :
fi
/usr/libexec/surface-pro-x/rmtfs-prepare >/dev/null 2>&1 || :

%files
/usr/lib/kernel/install.d/95-surface-pro-x.install
/usr/lib/modprobe.d/surface-pro-x-tcs3430.conf
/usr/lib/dracut/dracut.conf.d/90-surface-pro-x.conf
%dir /usr/lib/systemd/system/rmtfs.service.d
/usr/lib/systemd/system/rmtfs.service.d/90-surface-pro-x.conf
%dir /usr/libexec/surface-pro-x
/usr/libexec/surface-pro-x/rmtfs-prepare
/usr/lib/udev/rules.d/65-surface-pro-x-rmtfs.rules
/usr/lib/udev/rules.d/66-surface-pro-x-audio.rules
/usr/lib/udev/rules.d/67-surface-pro-x-bluetooth.rules
/usr/lib/udev/rules.d/68-surface-pro-x-touch.rules
/usr/libexec/surface-pro-x/surface-pro-x-touch
/usr/lib/systemd/system/surface-pro-x-touch@.service
/usr/share/wireplumber/wireplumber.conf.d/51-surface-pro-x-audio.conf
/usr/libexec/surface-pro-x/surface-pro-x-audio-sleep
/usr/lib/systemd/system/surface-pro-x-audio-sleep.service
/usr/lib/systemd/system/sleep.target.wants/surface-pro-x-audio-sleep.service
/usr/lib/systemd/system/surface-pro-x-touch-resume.service
/usr/lib/systemd/system/sleep.target.wants/surface-pro-x-touch-resume.service
/usr/libexec/surface-pro-x/surface-pro-x-bt-address
/usr/lib/systemd/system/surface-pro-x-bt-address.service
/usr/lib/systemd/system-preset/50-surface-pro-x.preset
/usr/sbin/surface-pro-x-install
/usr/sbin/surface-pro-x-diag
%dir /var/lib/rmtfs
%dir /usr/share/alsa/ucm2/Microsoft
%dir /usr/share/alsa/ucm2/Microsoft/SurfaceProX
/usr/share/alsa/ucm2/Microsoft/SurfaceProX/SurfaceProX.conf
/usr/share/alsa/ucm2/Microsoft/SurfaceProX/HiFi.conf
/usr/share/alsa/ucm2/conf.d/sdm845/sdm845.conf
%dir /etc/tuned/profiles/powersave
%dir /etc/tuned/profiles/balanced-battery
%dir /etc/tuned/profiles/balanced
%dir /etc/tuned/profiles/throughput-performance
%config(noreplace) /etc/tuned/profiles/powersave/tuned.conf
%config(noreplace) /etc/tuned/profiles/balanced-battery/tuned.conf
%config(noreplace) /etc/tuned/profiles/balanced/tuned.conf
%config(noreplace) /etc/tuned/profiles/throughput-performance/tuned.conf

%posttrans
# Re-apply the active power profile with the Surface versions.
systemctl try-restart tuned.service >/dev/null 2>&1 || :

%postun
if [ $1 -eq 0 ]; then
    systemctl try-restart tuned.service >/dev/null 2>&1 || :
    # The loader link from %post, if it's still ours.
    if [ "$(readlink /usr/lib64/ld-linux-aarch64.so.1 2>/dev/null)" = "../lib/ld-linux-aarch64.so.1" ]; then
        rm -f /usr/lib64/ld-linux-aarch64.so.1
    fi
    # Without the package, the next install must rebuild the images again.
    rm -f /var/lib/surface-pro-x/dracut-conf.sha256
fi

%changelog
* Mon Dec 28 2026 Surface Pro X Fedora kit <spx@localhost> - 1.33-1
- Don't add efi=novamap and clk_ignore_unused twice when they are both
  built in and in /etc/surface-pro-x/kernel-args.

* Mon Dec 28 2026 Surface Pro X Fedora kit <spx@localhost> - 1.32-1
- The boot-entry plugin adds the arguments in /etc/surface-pro-x/kernel-args
  to its own instead of replacing them. Installs from the image have that
  file, so 1.31's new arguments never reached their boot entries.
- Installing the package updates the boot entries of kernels already
  installed.

* Mon Dec 28 2026 Surface Pro X Fedora kit <spx@localhost> - 1.31-1
- Boot with fw_devlink.sync_state=timeout deferred_probe_timeout=60: the
  clock, interconnect and power-rail drivers stayed at their boot-time
  maximum waiting for devices that never get a driver. Sleep power went
  from about 1.5 W to 0.66 W.

* Sat Dec 26 2026 Surface Pro X Fedora kit <spx@localhost> - 1.30-1
- Drop surface-pro-x-video-sleep.service: the video core's firmware can't
  be started again after the driver is unloaded (TrustZone's second start
  never runs it), so unloading around sleep left no video until a reboot.
  Kernel 6.18.3-39 keeps the core powered through sleep instead, at no
  measurable cost in sleep power

* Sat Dec 19 2026 Surface Pro X Fedora kit <spx@localhost> - 1.29-1
- surface-pro-x-video-sleep.service: unload the experimental video core
  driver (venus with sc8180x_experimental=1) before sleep and load it
  again after resume; while loaded it keeps the core powered and blocks
  sleep, and only a reload restarts its firmware reliably so far

* Fri Dec 18 2026 Surface Pro X Fedora kit <spx@localhost> - 1.28-1
- surface-pro-x-install: a drive without Windows (Fedora on the whole
  drive) is a normal case now, so say that instead of warning

* Fri Dec 18 2026 Surface Pro X Fedora kit <spx@localhost> - 1.27-1
- Initramfs builds: link /usr/lib64/ld-linux-aarch64.so.1 to the loader in
  /usr/lib, so dracut-install finds it by name instead of opening every
  library in /lib64 and /usr/lib64 about 500 times per image (6.5 of the
  11 minutes one image took); zstd level 3 instead of 15; leave out the
  FIPS dracut modules. Rebuilds every initramfs once

* Fri Dec 18 2026 Surface Pro X Fedora kit <spx@localhost> - 1.26-1
- dracut: leave out the amdgpu, radeon and nouveau drivers and their
  firmware (over 100 MB of the 168 MB initramfs, and likely most of its build
  time), and network/SAN storage modules; rebuilds every initramfs once
- surface-pro-x-audio-sleep: "off" stops the audio DSP and brings
  PipeWire back without it (for Lambda Manager's Stop button)

* Fri Dec 18 2026 Surface Pro X Fedora kit <spx@localhost> - 1.25-1
- Audio profile: built-in microphones (DMIC0/DMIC1 through DEC0/DEC1 to
  MultiMedia2); needs kernel-spx 6.18.3-25 or later for the mic bias

* Thu Dec 17 2026 Surface Pro X Fedora kit <spx@localhost> - 1.24-1
- Rebuild the initramfs of installed kernels only when the dracut settings
  changed (checksum in /var/lib/surface-pro-x), instead of on every update
  of this package; each rebuild takes minutes on the Surface

* Tue Dec 15 2026 Surface Pro X Fedora kit <spx@localhost> - 1.23-1
- dracut: put the system cache driver (llcc-qcom) and the GPU firmware in
  the initramfs, so the display driver takes over the screen during the
  initramfs (about 10 s) instead of about 25 s into boot, and the boot
  splash can show

* Mon Dec 14 2026 Surface Pro X Fedora kit <spx@localhost> - 1.22-1
- Power Save: fast cores capped at 1536 MHz instead of 1882 MHz

* Mon Dec 14 2026 Surface Pro X Fedora kit <spx@localhost> - 1.21-1
- Power profiles: Surface versions of tuned's powersave (fast cores capped
  at 1882 MHz, GPU at 315 MHz), balanced-battery (fast cores at 2362 MHz)
  and throughput-performance (schedutil instead of pinned clocks), from
  measurements on the Surface

* Sun Dec 13 2026 Surface Pro X Fedora kit <spx@localhost> - 1.20-1
- Audio profile: remove the HDMI device for now. With a display connected
  the DSP doesn't answer the DisplayPort port start (3 s timeout, then
  error 9), so selecting it only hung playback

* Sun Dec 13 2026 Surface Pro X Fedora kit <spx@localhost> - 1.19-1
- Audio profile: HDMI priority 50, below the speakers (100). With 200,
  WirePlumber picked the HDMI profile with no display connected; the
  DisplayPort link refused to start and the card was left with no
  profile, so the speakers disappeared. The monitor is now picked by hand

* Sun Dec 13 2026 Surface Pro X Fedora kit <spx@localhost> - 1.18-1
- Audio profile: fix WirePlumber stalling and no speakers (1.17). With
  MultiMedia4 routed to DisplayPort from the start, WirePlumber's probe
  made the DSP try to start DisplayPort without a display (3 s timeout per
  attempt) until WirePlumber was killed. HDMI now shares MultiMedia1 with
  the speakers, routed to DisplayPort only while HDMI is selected, as in
  the X1E profiles; HDMI and Speaker are separate profiles again

* Sun Dec 13 2026 Surface Pro X Fedora kit <spx@localhost> - 1.17-1
- Audio profile: DisplayPort audio now shows up. MultiMedia4 is routed to
  DisplayPort in the verb instead of only when the HDMI device is enabled:
  PipeWire probes each device's PCM, and a front end with no route can't
  be opened, so the device was dropped. HDMI no longer conflicts with the
  speakers (separate stream), so both outputs are offered side by side

* Sat Dec 12 2026 Surface Pro X Fedora kit <spx@localhost> - 1.16-1
- Audio profile: an HDMI/DisplayPort device for a display on the bottom
  USB-C port (needs kernel-spx 6.18.3-17, which adds the DisplayPort audio
  link and the "DP0 Jack"). It's only offered while a display that takes
  audio is connected

* Fri Dec 11 2026 Surface Pro X Fedora kit <spx@localhost> - 1.15-1
- Blacklist the tcs3430 ambient light sensor driver: system sleep hangs
  while it is loaded (kernel-spx -12 and -13), cause not found yet. An
  empty /etc/modprobe.d/surface-pro-x-tcs3430.conf turns it back on
- Boot entries: keep only the Surface Pro X device tree in
  /boot/dtb-<version>. Fedora's kernel-install copies every device tree
  the kernel builds (about 79 MB per kernel), which filled the 1 GiB /boot

* Fri Oct 30 2026 Surface Pro X Fedora kit <spx@localhost> - 1.14-1
- Boot entries: when a kernel is removed, also remove its entries named
  after the image's temporary machine id (they were left behind and showed
  up in GRUB without the Surface Pro X kernel arguments)
- Installer: mask systemd-repart.service on the installed system; it only
  grows the USB image and failed on every boot from the internal drive

* Sun Oct 25 2026 Surface Pro X Fedora kit <spx@localhost> - 1.13-1
- Touch: restart iptsd after resume (surface-pro-x-touch-resume.service);
  the touchscreen comes back from sleep in single-touch mode

* Sun Oct 25 2026 Surface Pro X Fedora kit <spx@localhost> - 1.12-1
- Sleep: replace the system-sleep hook with surface-pro-x-audio-sleep.service
  (before sleep.target). systemd-sleep freezes user.slice before running
  hooks, so PipeWire kept /dev/snd open, the sound card removal during the
  ADSP stop blocked forever and every suspend attempt failed to freeze
- Close any remaining /dev/snd users before stopping the ADSP; stop and
  restart alsa-state.service (alsactl daemon) around it

* Sun Oct 25 2026 Surface Pro X Fedora kit <spx@localhost> - 1.11-1
- Sleep hook: after restarting the ADSP, rebind the sound card if it
  doesn't come back by itself (the card driver gave up assembling it)

* Sat Oct 24 2026 Surface Pro X Fedora kit <spx@localhost> - 1.10-1
- UCM: drop the Headphones and headset Mic devices. The device has no
  jack, but the codec reports one; PipeWire then switched to Headphones and
  disconnected the speaker path, so all playback was silent
- Sleep: stop the audio DSP before suspend and restart it (and PipeWire)
  after resume; with the ADSP running, s2idle never woke up

* Sat Oct 24 2026 Surface Pro X Fedora kit <spx@localhost> - 1.9-1
- WirePlumber: play to the speakers in 16-bit; with PipeWire's default
  S24_LE the DSP output was about 48 dB too quiet

* Mon Oct 19 2026 Surface Pro X Fedora kit <spx@localhost> - 1.8-1
- Recommend iptsd for multitouch and pen input
- Touchscreen with iptsd: start iptsd through surface-pro-x-touch@.service,
  which holds the touchscreen open until spi-hid reports it ready (iptsd's
  own start fails on this transport); hide the digitizer's single-touch
  devices from libinput so contacts are not reported twice
- surface-pro-x-diag: collect touchscreen (spi-hid) and iptsd state

* Sun Oct 18 2026 Surface Pro X Fedora kit <spx@localhost> - 1.7-1
- udev: keep the SLIMbus controller, the codec's SoundWire link and the
  WSA881x speaker amplifiers out of runtime suspend (they drop off the bus
  between streams otherwise)
- Bluetooth: set a public address on the WCN3998 controller at boot
  (/etc/surface-pro-x/bluetooth-address, or derived from the machine id);
  without one the controller stays unconfigured and Bluetooth is missing

* Sat Oct 17 2026 Surface Pro X Fedora kit <spx@localhost> - 1.6-1
- dracut: revert the 1.5 change; starting the ADSP locks up the machine, so
  it must not start automatically at boot yet

* Sat Oct 17 2026 Surface Pro X Fedora kit <spx@localhost> - 1.5-1
- dracut: omit qcom_q6v5_pas from the initramfs so the ADSP/CDSP start after
  the root filesystem (with their firmware) is mounted

* Sat Oct 17 2026 Surface Pro X Fedora kit <spx@localhost> - 1.4-1
- kernel-install plugin: drop blank lines from BLS entries; Fedora GRUB stops
  parsing at the first one, which hid the devicetree line

* Sat Oct 17 2026 Surface Pro X Fedora kit <spx@localhost> - 1.3-1
- kernel-install plugin: also run for the "bls" layout Fedora reports on
  GRUB systems; it was skipping, so boot entries had no devicetree line

* Fri Oct 16 2026 Surface Pro X Fedora kit <spx@localhost> - 1.2-1
- Add experimental ALSA UCM profile

* Fri Oct 16 2026 Surface Pro X Fedora kit <spx@localhost> - 1.1-1
- Add surface-pro-x-diag

* Thu Oct 15 2026 Surface Pro X Fedora kit <spx@localhost> - 1.0-1
- Initial package

# Binary-only package: the kernel is cross-compiled by build-kernel.sh and the
# staged tree is passed in as Source0. Pass kver, kversion, krelease and
# kcommit with --define.

%global debug_package %{nil}
%global __os_install_post %{nil}
%global __strip /bin/true
%global _build_id_links none

Name:           kernel-spx
Version:        %{kversion}
Release:        %{krelease}
Summary:        Linux kernel for the Microsoft Surface Pro X (linux-surface spx branch)
License:        GPL-2.0-only
URL:            https://github.com/linux-surface/kernel
Source0:        kernel-spx-stage.tar
ExclusiveArch:  aarch64
AutoReqProv:    no

Requires:       coreutils
Requires:       kmod
Requires:       dracut
Requires(posttrans): systemd-udev
Requires(preun): systemd-udev
Recommends:     surface-pro-x-support
Recommends:     surface-pro-x-firmware

# Let dnf keep several versions installed side by side, like Fedora's kernel.
Provides:       installonlypkg(kernel)
Provides:       kernel-uname-r = %{kver}
Provides:       kernel-core-uname-r = %{kver}
Provides:       kernel-modules-uname-r = %{kver}
Provides:       kernel-modules-core-uname-r = %{kver}

%description
Linux %{kversion} from the linux-surface "spx" branch (commit %{kcommit}),
with the Surface Pro X device tree, built with a Fedora-compatible
configuration (SELinux, btrfs). Kernel %{kver}.

%prep
%setup -q -c -T
tar -xf %{SOURCE0}

%install
cp -a . %{buildroot}/

# File list for everything that was staged.
(cd %{buildroot} && find usr/lib/modules/%{kver} -mindepth 1 -maxdepth 1 | sed 's|^|/|') > %{_builddir}/kernel-files.list

# Files created later by depmod and kernel-install.
for f in alias alias.bin builtin.alias.bin builtin.bin dep dep.bin devname \
         softdep symbols symbols.bin weakdep; do
    touch %{buildroot}/usr/lib/modules/%{kver}/modules.$f
done
mkdir -p %{buildroot}/boot/dtb-%{kver}
for f in vmlinuz-%{kver} System.map-%{kver} config-%{kver} initramfs-%{kver}.img; do
    touch %{buildroot}/boot/$f
done

%posttrans
/usr/bin/kernel-install add %{kver} /usr/lib/modules/%{kver}/vmlinuz || exit $?

%preun
/usr/bin/kernel-install remove %{kver} || :

%files -f %{_builddir}/kernel-files.list
%dir /usr/lib/modules/%{kver}
%ghost /usr/lib/modules/%{kver}/modules.alias
%ghost /usr/lib/modules/%{kver}/modules.alias.bin
%ghost /usr/lib/modules/%{kver}/modules.builtin.alias.bin
%ghost /usr/lib/modules/%{kver}/modules.builtin.bin
%ghost /usr/lib/modules/%{kver}/modules.dep
%ghost /usr/lib/modules/%{kver}/modules.dep.bin
%ghost /usr/lib/modules/%{kver}/modules.devname
%ghost /usr/lib/modules/%{kver}/modules.softdep
%ghost /usr/lib/modules/%{kver}/modules.symbols
%ghost /usr/lib/modules/%{kver}/modules.symbols.bin
%ghost /usr/lib/modules/%{kver}/modules.weakdep
%ghost %attr(0755, root, root) /boot/vmlinuz-%{kver}
%ghost %attr(0644, root, root) /boot/System.map-%{kver}
%ghost %attr(0644, root, root) /boot/config-%{kver}
%ghost %attr(0600, root, root) /boot/initramfs-%{kver}.img
%ghost %dir /boot/dtb-%{kver}

%changelog
* Mon Dec 28 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Add the clk_unused_debug= boot option, which shows each unused clock on
  screen before switching it off (patch 0051)

* Mon Dec 28 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Add the clk_keep_unused= boot option, to find the clocks the firmware
  needs so clk_ignore_unused can go (patch 0050)

* Mon Dec 28 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Fix the spi-hid trace events, which didn't compile with event tracing on
  (-40 and -41 never built) (patch 0049)

* Mon Dec 28 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Let the unused PCIe 0, 1 and 3 power domains switch off; their always-on
  flag kept CX up, so the AOSS never slept (patch 0048)

* Sat Dec 26 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Turn on event tracing (CONFIG_FTRACE, CONFIG_ENABLE_DEFAULT_TRACERS) to
  find what keeps waking the CPUs at idle

* Sat Dec 26 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video: keep the Iris1 power domains on through system sleep; genpd
  switched them off and reset the core (patch 0047)

* Sat Dec 26 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video: keep the Iris1 core powered through system sleep instead of
  failing sleep; its firmware can't be started a second time (patch 0046)

* Sat Dec 26 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video: log the result of the TrustZone firmware shutdown and the status
  registers after a working boot, to debug the failing second boot (0045)

* Sat Dec 26 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video: the Iris1 firmware dump no longer deadlocks when the firmware fails
  to boot at power-on; a second modprobe venus_core hung forever (patch 0044)

* Sat Dec 26 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- GPU: the a680's GMEM range starts at 0, not 1 MiB (patch 0042, Val
  Packett, via Googlebook OS); likely fixes the displaced tiles in GTK 4
  apps on turnip
- GPU: highest_bank_bit 16 for the a680, matching the SC8180X UBWC config
  (patch 0043, from Googlebook OS)

* Sat Dec 19 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video core: power the core off and hand its codec power domains back
  when the driver is unloaded; they stayed under the stopped firmware's
  control, so every later load timed out until a reboot (patch 0041)

* Sat Dec 19 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video core: with venus_core.iris1_power_collapse=1, shut the firmware
  down when no video is open and boot it again when needed, instead of a
  regular power collapse (patch 0040); fixes a crash in -32's dump

* Sat Dec 19 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video core power collapse: don't halt the AXI port first, as Qualcomm's
  SM8150 driver doesn't (patch 0039); still opt-in with
  venus_core.iris1_power_collapse=1

* Sat Dec 19 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video core: keep it powered while the driver is loaded; power collapse
  works but the restart afterwards doesn't yet (patch 0038, option
  venus_core.iris1_power_collapse to test it)

* Sat Dec 19 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video core: power the codec with the core and hand the codec and CVP
  power domains to the firmware, as Qualcomm's SM8150 driver does; the
  firmware stopped reading commands after core init (patch 0037). New
  venus_core option fw_low_power_mode (default on)

* Sat Dec 19 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video core bring-up: on timeouts, print the firmware's state, queue
  indexes, debug messages and failure reason (patch 0036)

* Fri Dec 18 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video core: power the CVP block (MVS1 power domain and clocks) with the
  core, as Qualcomm's SM8150 driver does (patch 0035); on -27 the firmware
  answered core init but never went idle and didn't answer session init

* Fri Dec 18 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Video core: TrustZone now starts it (tested on -26). Patch 0034 adds
  Iris1's register setup from Qualcomm's SM8150 driver (interrupt mask,
  DSP queue registers, CPU clock gating), and keeps the core powered
  instead of failing if it doesn't report idle

* Fri Dec 18 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Build the video clock controller driver (CONFIG_SM_VIDEOCC_8150), which
  the video core needs for its clocks and power domains; without it
  venus-core's probe waited silently

* Fri Dec 18 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Built-in microphones get their bias supply (patch 0031)
- Experimental video core support: device-tree node with a firmware
  region at 0x8c000000 (patch 0032) and SC8180X data for the venus
  driver, started through TrustZone and only when venus-core is loaded
  with sc8180x_experimental=1 (patch 0033)

* Thu Dec 17 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Two more fixes from Googlebook OS for the Surface Pro X: don't park the
  display clock when the clock controller registers, so the firmware's
  picture stays until msm takes over (patch 0029), and DDR bandwidth votes
  for each GPU frequency (patch 0030)

* Thu Dec 17 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Sleep fixes from Googlebook OS for the Surface Pro X
  (github.com/lhf1a/googlebookos_surface_pro_x): keep the MM0 bus vote
  alive (AOSS deadlock in s2idle), runtime PM for GCC's CX domain, no
  retention level for MMCX, SPMI interrupt through the PDC so the power
  button can wake, freezable FastRPC waits and timerfd resume work
  (patches 0023-0028)

* Tue Dec 15 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Backlight: own brightness table that starts at 1 % instead of 0 %, so
  the lowest brightness setting no longer turns the screen off (patch 0022)

* Sun Dec 13 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- No headset detection: the codec's headset detection ran on the missing
  headphone jack and sent play/pause presses while the speakers were on,
  so players paused and resumed by themselves and the speakers popped
  (patch 0021)

* Sun Dec 13 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- DisplayPort audio fails at once without a display instead of making the
  DSP time out, which stalled WirePlumber (patch 0020)

* Sun Dec 13 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- External displays: the full mode list on the first plug (patch 0019).
  A probe while the link came up saw the connector disconnected and
  cleared its EDID, leaving only modes up to 1024x768 until a replug

* Sat Dec 12 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Audio on a display on the bottom USB-C port (patch 0015): DisplayPort
  playback link from the DSP to dp0, a MultiMedia4 stream for it, and a
  "DP0 Jack" in the sdm845 machine driver. Needs surface-pro-x-support 1.16
- surface_usbc_altmode handles USB-C events that arrive during sleep after
  resume (freezable workqueue), not while the PHYs may be unclocked
  (patch 0016)
- The EC's performance mode (normal, battery saver, better/best
  performance) as a platform profile: the platform profile class works
  without ACPI (patch 0017) and the Surface Pro X gets the platform
  profile device (patch 0018). CPU frequency governor schedutil from boot

* Sat Dec 12 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- External displays work (tested on -16 with a USB-C hub and a 3440x1440
  monitor at 60 Hz, both ports, both plug orientations)
- DisplayPort mode filter: the wide bus no longer halves the bandwidth a
  mode is assumed to need on the link, so modes the link can't carry (100
  Hz through a hub) are no longer offered and can't give a black screen
  (patch 0013)
- Allow HBR3 (8.1 Gbit/s per lane) on both USB-C DisplayPort links; link
  training falls back to HBR2 if the hub or cable can't do it (patch 0014)

* Sat Dec 12 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- External displays over USB-C (patch 0012): new surface_usbc_altmode
  driver turns the EC's USB-C events (orientation, DisplayPort pin
  assignment, hot-plug) into PHY switch and mux settings and DRM hot-plug,
  as pmic_glink_altmode does on other Snapdragon devices. The device tree
  describes both USB-C connectors and enables the two DisplayPort
  controllers (dp0 bottom port, dp1 top port, two lanes each)

* Sat Dec 12 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Tablet mode: the "book" state keeps the previous mode instead of always
  meaning laptop mode. The Surface also reports "book" when it's turned
  upright as a tablet (from "folded-back"), so -14 rotated the screen back
  to landscape in tablet use. Replaces -14's tablet_mode_in_book_state
  parameter (patch 0011)

* Fri Dec 11 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Tablet mode: the Type Cover's "book" state (Surface turned upright with
  the cover in laptop position) no longer counts as tablet mode, so the
  screen doesn't rotate while used as a laptop (patch 0011, new
  surface_aggregator_tabletsw.tablet_mode_in_book_state parameter)

* Fri Dec 11 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- tcs3430: system sleep hung with the driver's suspend/resume steps. New
  sleep_skip parameter turns each step off at runtime (default: both off,
  so sleep works while the cause is found); each step is logged
- tcs3430: lux_coef default 27400, calibrated against a phone lux meter

* Mon Oct 26 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Ambient light sensor: new tcs3430 IIO driver (patch 0010); the device
  tree now describes the sensor as the AMS TCS3430 it is, instead of an
  APDS9960 (which always read 0)

* Sun Oct 25 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- slim-ngd: only refuse transfers while the devices are being torn down,
  not whenever the state is DOWN; the -10 change also blocked the capability
  exchange at ADSP start, so audio didn't come up

* Sun Oct 25 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- slim-ngd: don't hold tx_lock while reporting devices absent on ADSP
  shutdown/SSR; the codec teardown writes over SLIMbus and took the same
  lock, so stopping the ADSP deadlocked (needed to stop it around sleep)

* Sat Oct 24 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- wcd934x: enable the speaker smart boost clock with bit 4 of
  BOOST_PATH_CTL (as in lpass-wsa-macro) instead of bit 0; the register
  read back 0x00 during playback, so the WSA881x boost control was never
  driven (candidate cause of the very low speaker level)

* Mon Oct 19 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- spi-hid: wait up to two seconds for the touchscreen to become ready
  instead of failing requests with -ENODEV right after it is opened (iptsd
  could not start once nothing else kept the touchscreen open)
- Device tree: lid switch (Hall sensor for the Type Cover, TLMM GPIO 121,
  as in Windows' ACPI LID0); closing the cover can suspend, opening wakes
- pinctrl-sc8180x: enable the PDC dual-edge wake IRQ workaround (as on
  SM8150/SDM845); without it the lid switch only saw the cover opening

* Mon Oct 19 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Device tree: sensor DSP (SLPI) with its FastRPC channel (sdsp); enable
  CONFIG_QCOM_FASTRPC. Accelerometer and magnetometer work with hexagonrpcd
  and libssc (tools/setup-sensors.sh)

* Sun Oct 18 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Separate SLIMbus width overrides for the codec channel definition
  (snd_soc_wcd934x.spx_rx_bps) and the ADSP port (q6afe-dai spx_slim_bits)

* Sun Oct 18 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Audio: SMMU stream IDs from the Windows IORT (SLIMbus 0x1b46/0x1b4d-0x1b51,
  q6asm 0x1b21); debug patches moved to kernel/debug-patches (not applied)
- snd-soc-sdm845: be_bits module parameter (16/24) to test the SLIMbus
  sample width between the DSP and the codec

* Sat Oct 17 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- SLIMbus/BAM: step logging through the DMA setup; spx_stop=3 stops before
  the BAM is started

* Sat Oct 17 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- SLIMbus NGD: step-by-step debug logging and the spx_stop module parameter
  (default 1 stops before the first register access, which kept freezing)

* Fri Oct 16 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Add audio device tree nodes (WCD9340, WSA881x, APR, SLIMbus); experimental

* Thu Oct 15 2026 Surface Pro X Fedora kit <spx@localhost> - %{kversion}-%{krelease}
- Local build of linux-surface spx kernel for Fedora

# How the kit works

The kit packages the linux-surface kernel, firmware and kernel arguments for
the Surface Pro X the Fedora way: as signed RPMs plus a few integration files,
installed into the official Fedora KDE aarch64 disk image. The map of the
repository is in the [README](../README.md#repository-layout).

The built packages do the following:

- **`kernel-spx`** installs like a Fedora kernel. dnf keeps several versions, and `kernel-install` builds the initramfs and boot entry.
- **The boot-entry plugin** (`95-surface-pro-x.install`) copies the device tree to `/boot/dtb-<version>/`. It adds a `devicetree` line and `efi=novamap clk_ignore_unused fw_devlink.sync_state=timeout deferred_probe_timeout=60` to that kernel's boot entry. The last two let the clock, bus and power-rail drivers lower their boot-time settings 60 seconds after boot, even though a few devices (video core, camera clocks, GPU management unit) never get a driver. Fedora's GRUB reads the `devicetree` key directly.
- **The firmware package** puts Surface-only files in `/usr/lib/firmware/qcom/msft/surface/pro-x-sq2/`. It puts its patched WiFi, Bluetooth and GPU files in `/usr/lib/firmware/updates/`, which the kernel checks first. That way nothing conflicts with Fedora's `linux-firmware` packages.
- **The rmtfs fix:** the modem's storage partitions can't be read from Linux yet, so `rmtfs` serves zero-filled dummy files instead. This is the same workaround as linux-surface's `rmtfs-dummy` package, and WiFi needs it. `pd-mapper` isn't needed; the kernel's built-in version supports this chip.
- **Kernel updates:** Fedora's stock kernel is removed from the image and excluded in `/etc/dnf/dnf.conf`. It has no Surface Pro X device tree, so it can't boot this device. You update the kernel by rebuilding `kernel-spx`.
- **Signing:** every RPM is signed with a local key that the kit creates in `out/signing/`. Fedora 45 rejects unsigned packages by default.

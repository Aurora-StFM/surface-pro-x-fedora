# Building

How to build the Surface Pro X packages and the USB disk image on a Fedora PC.
Once the image is on a USB drive, continue with [Installation](Installation.md).

> [!TIP]
> **Using Windows?** Build inside Fedora on WSL instead: follow [Building on Windows (WSL)](Building-on-Windows.md), then continue with [Installation](Installation.md).

You need a PC running Fedora (Workstation, KDE or any other edition), about 50 GB free disk space, and a 16 GB or larger USB drive. A fast PC builds the kernel in about 20–30 minutes. The image step runs ARM programs under emulation and takes another 20–40 minutes.

1. Get the kit into your home folder:

   ```bash
   sudo dnf install -y git
   git clone https://github.com/Aurora-StFM/surface-pro-x-fedora.git ~/surface-pro-x-fedora
   ```

2. Install the build dependencies and build everything:

   ```bash
   cd ~/surface-pro-x-fedora
   ./build.sh deps          # installs cross-compiler, rpm-build, qemu, ...
   sudo ./build.sh all      # kernel, firmware, support RPMs, then the image
   ```

   `deps` also registers qemu so the PC can run ARM programs. If the image step later says the `qemu-aarch64 binfmt handler` is missing, run `sudo systemctl restart systemd-binfmt` and check that `/proc/sys/fs/binfmt_misc/qemu-aarch64` exists.

   The results go in `out/`:

   - **`out/rpms/`:** `kernel-spx`, `surface-pro-x-firmware` and `surface-pro-x-support`
   - **`out/Fedora-KDE-SurfaceProX-44.raw`:** the bootable disk image

   Fedora 45 was delayed and is now expected on 3 November 2026. To build on it instead, run `FEDORA_RELEASE=45 sudo -E ./build.sh image` once it's out.

3. Write the image to the USB drive. Plug it in and find its device name. Look for the disk with the USB drive's size, for example `/dev/sdb`:

   ```bash
   lsblk -o NAME,SIZE,MODEL,TRAN
   ```

   Then write the image. **Everything on that drive is erased, so double-check the name:**

   ```bash
   sudo dd if=out/Fedora-KDE-SurfaceProX-44.raw of=/dev/sdX bs=4M status=progress conv=fsync
   ```

   If you prefer a graphical tool, Fedora Media Writer (`sudo dnf install mediawriter`) works too: choose "Select .iso file" and pick the `.raw` file.

   **Optional: firmware from your own Surface.** To use files pulled from your SQ1's own Windows instead of the linux-surface copies, run [`scripts/getfw.py`](https://github.com/linux-surface/aarch64-firmware) against your Windows partition or a Surface recovery image. Then build with `./build.sh firmware --from-dir <output>` and run `sudo ./build.sh image` again.

**Other Linux distributions:** `build.sh` checks that it runs on Fedora. On another distribution, a Fedora container (toolbox or distrobox) is the likely route for the package steps. The image step needs root, loop devices and qemu, and hasn't been tested in a container.

## Building pieces separately

For copy-paste blocks covering the whole rebuild and update cycle (build PC setup, building, pushing, installing on the Surface), see [Updating](Updating.md).

```bash
./build.sh kernel                      # out/rpms/kernel-spx-*.aarch64.rpm
./build.sh firmware [--from-dir DIR]   # out/rpms/surface-pro-x-firmware-*.noarch.rpm
./build.sh support                     # out/rpms/surface-pro-x-support-*.noarch.rpm
sudo ./build.sh image [--image Fedora-KDE-Desktop-Disk-44-….aarch64.raw.xz]
```

Environment overrides: `JOBS` (parallel compile jobs), `FEDORA_RELEASE`, `OUT_DIR`, `IMAGE_EXTRA_GB`, and any variable in `config.env`.

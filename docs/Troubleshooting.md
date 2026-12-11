# Troubleshooting

Common problems and what to try, and the tools that collect information for
bug reports or for getting more hardware working.

| Symptom | What to try |
|---|---|
| Stops right after the GRUB menu | In GRUB, press `e` and check the entry has `devicetree /dtb-…/qcom/sc8180x-surface-pro-x.dtb` and `efi=novamap clk_ignore_unused`. Fedora 44's GRUB starts the kernel through the firmware (`LoadImage`), so the [executable-memory problem](https://github.com/linux-surface/grub-image-aarch64) that older GRUB builds had on this device shouldn't happen. If it still hangs at "Loading kernel", boot with the [linux-surface GRUB image](https://github.com/linux-surface/grub-image-aarch64) and report back. |
| Black screen after boot messages | Known display handover issue. Restart and retry. If it happens every time, add `module_blacklist=msm` to the kernel arguments to stay on the basic framebuffer while debugging. |
| No WiFi | `journalctl -b -u rmtfs -u tqftpserv` and `sudo dmesg \| grep -iE 'q6v5\|mpss\|ath10k'`. Check that `/usr/lib/firmware/qcom/msft/surface/pro-x-sq2/` exists. |
| No Bluetooth, "No default controller available" | The WCN3998 has no address of its own, so Linux leaves it unconfigured. `surface-pro-x-support` 1.7 sets one at boot. Check with `systemctl status surface-pro-x-bt-address`. To use the address Windows uses (Device Manager → Bluetooth adapter → Properties → Advanced → Address), write it to `/etc/surface-pro-x/bluetooth-address`. Manual one-off fix: `sudo btmgmt --index 0 public-addr XX:XX:XX:XX:XX:XX`. |
| No Bluetooth, other | `sudo dmesg \| grep -i qca`. The firmware package provides the `crnv01`/`crbtfw01` links the [wiki](https://github.com/linux-surface/surface-pro-x/wiki/Bluetooth) describes. Also check `bluetoothctl show` and `sudo btmgmt info`. |
| Only single-touch, no pen | Run `./tools/setup-touch.sh`, then `./tools/setup-touch.sh --check`. Logs: `journalctl -b -u 'surface-pro-x-touch@*'`. |
| No touch at all with iptsd installed | iptsd isn't running, but the single-touch devices are hidden. `sudo systemctl restart surface-pro-x-touch@hidraw0`. Don't run a second iptsd by hand next to the service: when it exits it switches the touchscreen back to single-touch mode. |
| Only single-touch after waking from sleep | Fixed in `surface-pro-x-support` 1.13 (restarts iptsd after resume). By hand: `sudo systemctl restart 'surface-pro-x-touch@*'`. |
| Touch stops working until a reboot | Known intermittent spi-hid problem ([linux-surface#32](https://github.com/linux-surface/surface-pro-x/issues/32)). Reload the driver: `sudo modprobe -r spi_hid && sudo modprobe spi_hid`. |
| UEFI entry missing after a firmware update | Pick the drive from the Volume Down boot menu, then run `sudo efibootmgr --create --disk /dev/nvme0n1 --part <ESP#> --label "Fedora (Surface Pro X)" --loader '\EFI\fedora\shimaa64.efi'`. |

## Diagnostics

**On Fedora (on the Surface):**

```bash
sudo surface-pro-x-diag
```

It prints a short health summary and saves `surface-pro-x-diag-<date>.tar.gz` in your home folder. Inside are the kernel logs, the state of the modem and other chips, devices without a driver, firmware-loading results, and the USB, PCI, input, audio, power and CPU details. Nothing on the system is changed. MAC addresses, serial numbers, IP addresses and WiFi network names are masked; pass `--no-sanitize` to keep them.

The script is also in `support/files/`. You can copy it to a Surface that runs an older build and run it with `sudo bash surface-pro-x-diag`.

**On Windows (on the Surface):** in an administrator PowerShell, from the kit's `windows` folder:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\Collect-SurfaceProXInfo.ps1
```

It saves `SurfaceProX-windows-info-<date>.zip` on the Desktop with:

- every device with its hardware IDs and ACPI path
- the ACPI tables
- the driver `.inf` files
- the Qualcomm audio, camera, sensor and DSP driver configuration

To also get the SSDT tables, put `acpidump.exe` from Intel's ACPICA Windows tools next to the script. Use `-SkipDriverFiles` for a small zip. The driver files belong to Microsoft and Qualcomm, so share the zip for debugging but don't post it publicly.

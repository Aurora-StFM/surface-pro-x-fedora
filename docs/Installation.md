# Installation

How to install Fedora on the Surface Pro X next to Windows (dual boot), or on
its own on the whole drive, from the USB drive made in [Building](Building.md). Afterwards, set up touch and the sensors:
see [Hardware](hardware/README.md).

## Step 1: Prepare Windows on the Surface

1. **Back up**, and save your **BitLocker recovery key** (from Settings › Privacy & security › Device encryption, or https://aka.ms/myrecoverykey). Turning off Secure Boot makes BitLocker ask for the key on the next Windows start. You can avoid that by suspending BitLocker first:

   ```powershell
   manage-bde -protectors -disable C: -RebootCount 3
   ```

   On Windows Home that command fails with error `0x8031005a`. Home only has Device encryption, so check its switch instead. If Settings › Privacy & security › Device encryption shows **Off**, the drive isn't encrypted and there's nothing to suspend. To double-check, `manage-bde -status C:` should show `Conversion Status: Fully Decrypted`.

2. **Make room:** open Disk Management (`diskmgmt.msc`), right-click C:, choose **Shrink Volume**, and free at least 40 GB. Leave it as *Unallocated*; don't create a partition there.

3. **Turn off Secure Boot:** shut down. Hold **Volume Up**, press and release **Power**, and keep holding Volume Up until the Surface UEFI screen appears. Go to **Security › Secure Boot** and choose **Disabled** (on older firmware: **Change configuration › None**). Then exit.

## Step 2: Boot Fedora from USB

1. Plug in the USB drive. A USB-C stick or an adapter both work.
2. Shut down. Hold **Volume Down**, press and release **Power**, and keep holding until the Surface logo shows. It boots from USB.
3. In GRUB, pick **Fedora Linux (6.18.3-1.spx.aarch64)**.
   - Loading and unpacking the initramfs can take a minute, so wait.
   - A black screen for more than about 20 seconds is the known display issue. Hold Power to restart and try again.
4. On the first boot, SELinux relabels the files and the system reboots once. Then the KDE setup creates your user.
5. Check that the hardware works before installing to the SSD:

   ```bash
   systemctl status rmtfs tqftpserv           # both should be active
   sudo dmesg | grep -iE 'remoteproc|ath10k'  # modem DSP up, ath10k registered
   nmcli device wifi list                     # should list networks
   ```

## Step 3: Install next to Windows

From the USB system:

```bash
sudo surface-pro-x-install          # add --disk /dev/nvme0n1 if it picks the wrong disk
```

The installer does the following:

- Shows the free space it found and the partitions it will create (600 MiB EFI, 1 GiB `/boot`, and the rest as btrfs root), then asks you to type `YES`.
- Creates those partitions **only in the unallocated space**. Windows and its EFI partition are never modified.
- Copies the running system with btrfs send/receive and updates every UUID reference.
- Adds a **Windows Boot Manager** item to the GRUB menu and creates a UEFI entry named **Fedora (Surface Pro X)**.

When it finishes, remove the USB drive and reboot. GRUB lets you choose Fedora or Windows. You can also hold Volume Down at power-on and pick from the Surface boot menu.

If `efibootmgr` fails, the script prints the `bcfg` command to add the entry from a UEFI shell, as described on the [linux-surface wiki](https://github.com/linux-surface/surface-pro-x/wiki/Basic-Setup#manual-uefi-boot-entry).

### Fedora only, without Windows

To use the whole drive for Fedora, give it an empty partition table from the
USB system before running the installer. **This erases everything on the
drive, Windows and its recovery partition included**; to get Windows back
later, use Microsoft's recovery image for the Surface Pro X. Of Step 1, only
the backup and turning off Secure Boot apply.

```bash
lsblk -d -o NAME,SIZE,MODEL                         # the internal drive is nvme0n1; the USB drive is sda
echo 'label: gpt' | sudo sfdisk --wipe always /dev/nvme0n1
sudo surface-pro-x-install --disk /dev/nvme0n1
```

The installer then fills the whole drive, and GRUB starts Fedora with no
Windows entry.

## Removing Fedora

1. In Windows Disk Management, delete the three "Fedora" partitions.
2. In an admin PowerShell, delete the leftover boot entry: run `bcdedit /enum firmware` to find its identifier, then `bcdedit /delete {id}`.
3. Turn Secure Boot back on in the Surface UEFI.

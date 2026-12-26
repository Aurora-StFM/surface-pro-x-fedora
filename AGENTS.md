# AGENTS.md

Guidance for AI coding agents (and humans) working on the Surface Pro X
Fedora kit. Read this before changing anything; the README and the wiki
(`docs/`) have the user-facing detail, and
[`docs/development/Handover.md`](docs/development/Handover.md) has the current
state of the maintainer's install.

## What this repository is

A kit that builds Fedora KDE Plasma for the Microsoft Surface Pro X (SQ1/SQ2,
Qualcomm SC8180X) and installs it next to Windows. It doesn't ship images or
firmware: it builds three signed RPMs and puts them into the official Fedora
KDE aarch64 disk image on the user's own PC.

- **`kernel-spx`:** the linux-surface kernel (`linux-surface/kernel`, pinned
  in `config.env`: `KERNEL_COMMIT`, `KERNEL_VERSION`), cross-compiled with the
  patches in `kernel/patches/` and the extra config in `kernel/fedora.config`.
  The Surface's device tree is
  `arch/arm64/boot/dts/qcom/sc8180x-surface-pro-x.dts`.
- **`surface-pro-x-firmware`:** linux-surface's firmware repository (pinned
  `FIRMWARE_COMMIT`) or files from the user's own Windows (`--from-dir`).
- **`surface-pro-x-support`:** boot-entry plugin, initramfs settings, udev
  rules, services, the dual-boot installer and the diagnostics tool
  (`support/surface-pro-x-support.spec`, files in `support/files/`).

## Layout

```
build.sh                   entry point: deps, kernel, firmware, support, image, all
config.env                 pinned versions and KERNEL_PKG_RELEASE
lib/common.sh              shared helpers (signing, checks)
kernel/                    kernel build script, spec, config fragments
kernel/patches/            patches applied with git apply before building
kernel/debug-patches/      bring-up logging, not applied by default
firmware/                  firmware package build script and spec
support/                   support package spec and its files
image/build-image.sh       turns the Fedora image into the USB image
tools/                     setup scripts run on the Surface (touch, sensors, audio)
tools/patches/<project>/   fixes the setup scripts apply to projects they build from source
windows/                   PowerShell export of device and driver info from Windows
docs/                      wiki source (Home, Building, Installation, hardware/, development/)
.github/                   wiki sync workflow and script
```

## You can't test here

The kit only runs on the maintainer's machines: a Fedora build PC and the
Surface itself. Agents can't build the kernel for the device, flash anything
or see the hardware. So:

- Keep changes small and reviewable. Run `bash -n` on shell scripts, and test
  logic that doesn't need the device (for example the boot-entry plugin with
  `SPX_TEST_ROOT` pointed at a fake `/boot`).
- Check facts against the actual sources (the pinned linux-surface kernel,
  KWin, systemd) with shallow or sparse clones instead of assuming. Several
  obvious-looking explanations turned out wrong here.
- Hand the maintainer exact copy-paste commands for the build PC and the
  Surface, say what output to expect, and ask for the output back.

## Conventions

- **Version bumps:** any change to a kernel patch or `kernel/fedora.config`
  bumps `KERNEL_PKG_RELEASE` in `config.env` and adds a `%changelog` entry in
  `kernel/kernel-spx.spec`. Any change in `support/` bumps `Version:` in
  `support/surface-pro-x-support.spec` with a changelog entry.
- **Kernel patches** are `git format-patch` files, numbered in order. To
  change one, apply it to a checkout of the pinned kernel (a blobless clone and
  only the files the patch touches are enough), amend, and regenerate it, so
  `git apply` still accepts it.
- **System files come from packages.** Fixes that users need go into
  `surface-pro-x-support`, not into instructions to copy files to `/etc`.
  Hand-copied files in `/etc` override the packaged ones and get forgotten.
- **`tools/` scripts** install things Fedora's packages can't provide (iptsd
  builds, the sensor stack in `/usr/local`) and must have a `--remove` or
  `--check` mode where it makes sense.
- **Docs:** user-facing changes update the README status table and the
  matching page in `docs/`; finished or new work updates
  [`docs/Roadmap.md`](docs/Roadmap.md).

## Docs and wiki

- `docs/` is the source of the GitHub wiki. A workflow
  (`.github/workflows/wiki.yml`, `.github/scripts/sync_wiki.py`) regenerates
  the wiki on every push to `main` that touches `docs/`. **Edit `docs/`, never
  the wiki**; wiki edits are overwritten.
- `docs/Home.md` is the wiki Home; its links set the sidebar order. A folder
  with a `README.md` is a section (`docs/hardware/`, `docs/development/`).
  Page names come from each file's first `# ` title and must be unique.
- Link between docs with relative Markdown links (`[Installation](Installation.md)`);
  the sync script turns them into wiki links.

## Commits

- Author commits as the maintainer:
  `Aurora-StFM <84717132+Aurora-StFM@users.noreply.github.com>`.
- Credit the agent with a `Co-Authored-By:` trailer.
- Short imperative subject; the body explains *why*.
- Push directly to `main` (the maintainer asked for this, Dec 2026); no
  branches or pull requests needed. Check before pushing: `bash -n` on
  scripts, and for kernel patches, that every patch in `kernel/patches/`
  still applies in order to a clean checkout of the pinned kernel and
  touches only the files it should. Don't rewrite published history.

## Pitfalls already hit

- **`/boot` is only 1 GiB.** Each kernel's generic initramfs is about 168 MB
  (`hostonly="no"`, so the system boots from USB and NVMe), and Fedora's
  `kernel-install` copies every device tree the kernel builds (79 MB) to
  `/boot/dtb-<version>`. Support 1.15 trims the device trees; dnf still needs
  room for one more kernel than it keeps while installing. In the generic
  initramfs, dracut packed every graphics driver with its firmware (amdgpu,
  radeon, nouveau with NVIDIA's GSP files: over 100 MB); support 1.26 omits
  them. Building one image took 11-15 minutes on the Surface, and support
  updates rebuild images only when the dracut settings change (1.24).
  Profiling (`tools/dracut-profile.sh`) found the real cost: dracut-install
  looks up `ld-linux-aarch64.so.1` by name in `/lib64` and `/usr/lib64`
  first, and on a miss opens every library there to compare sonames, about
  500 times per image (6.5 minutes). On aarch64 the loader lives in
  `/usr/lib`; support 1.27 adds a `/usr/lib64` link to it, plus zstd level 3
  and no FIPS modules. An atomic image needs the same link.
- **systemd-sleep freezes `user.slice` before running system-sleep hooks.**
  Anything that has to stop user processes (PipeWire) before sleep must be a
  service ordered before `sleep.target`, not a hook.
- **systemd runs sleep hooks only from `/usr/lib/systemd/system-sleep/`,**
  not from `/etc/systemd/system-sleep/`. `tools/sleep-log.sh` put its hook in
  `/etc` until Dec 2026 and never logged anything.
- **A frozen kernel can't save its log.** For sleep hangs, use
  `echo devices > /sys/power/pm_test` to run only the drivers' sleep steps,
  and narrow down by experiment (module parameters that can be changed at
  runtime save a kernel rebuild per test).
- **Don't wrap commands that prompt for sudo in `timeout`.** It locked the
  maintainer's terminal.
- **Hardware details are in
  [`docs/development/Hardware-findings.md`](docs/development/Hardware-findings.md)**;
  the short version of the hard-won ones is in the Handover's "Key findings".

## Working with the maintainer

The maintainer runs commands on the Surface and pastes the output back, and
is learning Linux kernel and system work through this project. Explain what
a change does and why, give exact copy-paste blocks, and deliver scripts as
files (remind them to `chmod +x`). For problems, explain the cause and the
fix rather than leaving them to work it out.

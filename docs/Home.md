# Fedora KDE for the Surface Pro X

An unofficial kit that builds Fedora KDE Plasma for the Microsoft Surface
Pro X (SQ1/SQ2) and installs it next to Windows (dual boot) or on its own. It packages the
[linux-surface](https://github.com/linux-surface/surface-pro-x) kernel,
firmware and kernel arguments the Fedora way, as signed RPMs installed into
the official Fedora KDE aarch64 disk image.

> [!WARNING]
> **Experimental.** Written with an AI assistant and tested by one person on
> one Surface Pro X SQ1. Not affiliated with linux-surface or the Fedora
> Project. See the [README](../README.md) for details.

## Sections

- **[Building](Building.md):** build the packages and the USB image on a
  Fedora PC.
- **[Building on Windows (WSL)](Building-on-Windows.md):** the same, inside
  Fedora on WSL.
- **[Installation](Installation.md):** prepare Windows, boot from USB and
  install next to Windows.
- **[Hardware](hardware/README.md):** setting up touch and pen, sensors and
  audio.
- **[Updating](Updating.md):** keeping the system and the kit's packages up
  to date.
- **[Troubleshooting](Troubleshooting.md):** common problems and the
  diagnostics tools.
- **[How the kit works](How-the-kit-works.md):** what the packages do to the
  system.
- **[Roadmap](Roadmap.md):** what's left to do.
- **[Development](development/README.md):** hardware findings and the
  current state of the work.

What works and what doesn't is in the [status table](../README.md#status).

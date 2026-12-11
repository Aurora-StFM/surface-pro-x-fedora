# Touch and pen

Without extra software the touchscreen runs in its single-touch fallback mode. [iptsd](https://github.com/linux-surface/iptsd) from linux-surface switches it to multitouch mode and turns the raw sensor data into finger and pen input (gestures, pinch-to-zoom, palm rejection, pen pressure). On the Surface Pro X it reads the touchscreen through the `spi_hid` driver.

On the Surface, from the kit folder:

```bash
./tools/setup-touch.sh
```

It installs iptsd from Fedora if Fedora has it, and otherwise builds an RPM from the upstream release (a few minutes) and installs that, so `sudo dnf remove iptsd` undoes it. It also sets up `surface-pro-x-touch@.service`, which starts iptsd for the touchscreen, and a udev rule that hides the touchscreen's single-touch devices from KDE so a finger isn't counted twice.

iptsd's own automatic start doesn't work here: the touchscreen driver (`spi_hid`) powers the touchscreen down when nobody has it open, and rejects requests for a few milliseconds after it is opened again, which is exactly when iptsd asks for the touchscreen's settings. The service opens the touchscreen first, waits for the driver's `ready` flag, then starts iptsd. kernel-spx 6.18.3-8 also makes the driver wait instead of rejecting the request. `surface-pro-x-support` 1.8 or later recommends iptsd, so it is pulled in automatically wherever a repository provides it. `./tools/setup-touch.sh --check` shows the touchscreen and iptsd state.

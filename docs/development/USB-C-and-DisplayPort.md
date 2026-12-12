# USB-C and DisplayPort

How the Surface Pro X reports USB-C and DisplayPort alternate mode, as
recorded on an SQ1 with `tools/ssam-usbc-monitor.py` and a USB-C hub with
HDMI (12 December 2026). It confirms and completes the layout from
[linux-surface/surface-pro-x issue #35](https://github.com/linux-surface/surface-pro-x/issues/35).

Other Snapdragon laptops get these events from the ADSP through pmic_glink.
The Surface Pro X has no pmic_glink; its embedded controller (SAM) sends them
instead, and Windows translates them with `SurfaceUsbCMuxAcpiFilterDriver.sys`.

## Enabling the events

Through the standard SAM event registry:

| | |
|---|---|
| Registry | target category `0x01`, target ID `0x01`, enable `0x0b`, disable `0x0c` |
| Event ID | target category `0x1b` (`SSAM_SSH_TC_USC`), instance `0x00` |
| Flags | `SSAM_EVENT_SEQUENCED` |

Right after enabling, the EC reports the current state of both ports (one
event per port), so a driver gets the initial state without asking.

## Event

Target category `0x1b`, target ID `0x01`, command ID `0x02`, instance `0x00`,
11 bytes:

| Byte | Meaning | Values |
|---|---|---|
| 0–3 | sequence number (little endian) | increments with every new event |
| 4 | port | `0` bottom, `1` top |
| 5 | cable orientation | `0` normal, `1` flipped, `2` nothing connected |
| 6 | event type | `0` disconnected, `1` connected, `3` DisplayPort |
| 7 | unknown | `2` when disconnected, otherwise `0` |
| 8 | DisplayPort configuration (probably the lane/pin mapping) | `4` normal orientation, `10` flipped, `0` outside DisplayPort mode |
| 9 | hot-plug detect | `1` a display is connected, `0` none |
| 10 | unused | always `0` |

## Acknowledgement

Each event must be acknowledged; otherwise the EC sends it again every 2
seconds, 5 times in all, with the same sequence number.

Request: target category `0x1b`, target ID `0x01`, command ID `0x03`, instance
`0x01`, no response, 12-byte payload: sequence number (u32), port (u32),
`0` (u32). Status `0` on success, and the event isn't repeated.

## Sequences seen

Hub plugged in, then a display connected to the hub, the display unplugged,
then the hub unplugged:

| Event | Port | Orientation | Type | DP config | Hot-plug |
|---|---|---|---|---|---|
| hub plugged in | 1 | 0 | 1 connected | 0 | 0 |
| ~230 ms later | 1 | 0 | 3 DisplayPort | 4 | 0 |
| display connected | 1 | 0 | 3 DisplayPort | 4 | 1 |
| display unplugged | 1 | 0 | 3 DisplayPort | 4 | 0 |
| hub unplugged | 1 | 2 | 0 disconnected | 0 | 0 |

If the hub is unplugged while a display is still connected, two events arrive
about 20 ms apart: "disconnected" with hot-plug still `1`, then "disconnected"
with hot-plug `0`. Flipped cables and the bottom port behave the same, with
orientation `1` / DP config `10` and port `0`.

## What a driver needs to do

Like `pmic_glink_altmode` does for pmic_glink devices:

- enable the events, acknowledge each one, and ignore repeats of a sequence
  number already handled
- per port: set the USB-C orientation switch, and on type `3` put the QMP
  combo PHY into DisplayPort mode (USB + DP) with that orientation; back to
  USB only on disconnect
- report hot-plug (byte 9) to the DisplayPort controller through a
  `drm_aux_hpd_bridge`

On the device tree side this needs the DisplayPort controllers (`mdss_dp0`,
`mdss_dp1`) enabled and connected to the USB-C QMP PHYs, as on the Lenovo
Flex 5G. Still open: what routes the SBU lines (DisplayPort AUX) on the
Surface Pro X. The Flex 5G uses a GPIO-controlled SBU mux; the Surface's
ACPI tables should show whether it has one and which GPIOs it uses.

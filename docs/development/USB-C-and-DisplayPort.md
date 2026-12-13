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

Byte 8 is the DisplayPort pin assignment in Qualcomm's numbering (1–6 = A–F),
with 6 added for a flipped cable: the Windows DSDT's `\_SB.PMGK.UPAN` method
decodes it the same way (`VDPP`, `+= 0x06` when `VCCS == One`). The USB-C
HDMI hub uses **4 = pin assignment D** (2 DisplayPort lanes plus USB 3).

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
Flex 5G.

## The driver (kernel -16)

Patch 0012 adds `drivers/platform/surface/surface_usbc_altmode.c`
(`CONFIG_SURFACE_USBC_ALTMODE`, module `surface_usbc_altmode`) and the device
tree to go with it:

- A `usb-c` node (`microsoft,surface-pro-x-usbc`) with two `usb-c-connector`
  children. `reg` is the SAM port number: `0` is the bottom port, wired to
  `usb_prim` (`a600000.usb`), `1` the top port, on `usb_sec` (`a800000.usb`),
  checked by plugging a USB stick into each port. Each connector's `port@0`
  links to the controller's high-speed endpoint and `port@1` to its QMP PHY.
- The QMP PHYs get `orientation-switch`. As on the Flex 5G they don't get
  `mode-switch`, so the PHY stays in its default USB + DP mode (pin
  assignment D: two lanes USB 3, two lanes DisplayPort). The driver still
  passes the pin assignment to any mode switch the connector is linked to.
- `mdss_dp0` (bottom port) and `mdss_dp1` (top port) are enabled with
  `data-lanes = <0 1>` and linked to their PHY's DisplayPort input.

The driver registers for the USC events, which makes the EC report both
ports right away. In an ordered workqueue it acknowledges each event, skips
resends, sets the PHY orientation, and for type `3` sets DisplayPort mode
and reports byte 9 as hot-plug to the `drm_aux_hpd_bridge` on that
connector, which the MSM DisplayPort driver sees as its next bridge. Every
event is logged as `surface_usbc_altmode ... event N: port P orientation O
type T pin X hpd H`, so `dmesg` shows what the EC sent while this is being
tested.

### Results

Kernel -16 with a USB-C hub (HDMI out, pin assignment D) and a 3440x1440
monitor: hot-plug, orientation and both ports work. 1920x1080 and 3440x1440
at 60 Hz show a picture; 100 Hz stays black. Two lanes at HBR2 carry 8.64
Gbit/s, and 3440x1440 at 100 Hz needs about 13. The mode was offered anyway
because the MSM DP driver halved the pixel clock for the wide bus before its
link bandwidth check, too (fixed in patch 0013). Without `link-frequencies`
on the DP output endpoint the driver also caps the link at HBR2; patch 0014
allows HBR3.

Kernel -18 on the same hub: 100 Hz is no longer offered (the hub's link is
two lanes at HBR2), and 60 Hz is the highest mode. Once, right after
plugging in, only 1024x768 and lower were offered until the HDMI cable was
replugged: `drm_bridge_connector` sends the hot-plug uevent as soon as HPD
goes high, KWin probed while the DP driver was still reading the EDID and
training the link, saw the connector disconnected, and the probe helper
cleared the connector's EDID; the next probe found no modes. Patch 0019
(kernel -19) restores the EDID the DP driver read in `.get_modes`.

### Audio

Patch 0015 (kernel -18) adds a `DisplayPort Playback` link to the sound card:
the DSP's `DISPLAY_PORT_RX` port to the dp0 controller's HDMI codec, plus a
`DP0 Jack` control (and a MultiMedia4 stream, now unused). The UCM profile's
`HDMI` device (support 1.18) shares MultiMedia1 with the speakers, as the X1E
profiles share it between headphones and DisplayPort: the verb routes it to
the speakers and selecting HDMI moves it to `DISPLAY_PORT_RX`. Two earlier
attempts failed: in 1.16 MultiMedia4 had no route while PipeWire probed it, so
the device was dropped; in 1.17 it was routed to DisplayPort from the start,
and with no display the DSP refuses the port (`AFE enable for port 0x6020
failed`, error 9 and then a 3 s timeout), which stalled WirePlumber until it
was killed. Patch 0020 (kernel -20) also fails the DisplayPort link's startup
at once while `DP0 Jack` is off.

**Not working yet (13 Dec 2026).** With a display connected (jack on, ELD
valid) and the HDMI profile selected, the DSP doesn't answer
`AFE_PORT_CMD_DEVICE_START` (0x100e5) for port 0x6020: the first attempt
times out after 3 s (-110) and a retry gets `ADSP_EALREADY` (9). The DSP
apparently waits for something mainline doesn't do. Candidates to check
against Qualcomm's downstream kernel for this generation (msm-4.14,
SM8150/SC8180X): DisplayPort-specific AFE parameters such as the DPTX
controller index (`AFE_PARAM_ID_HDMI_DPTX_IDX_CFG`; the SC8180X has three DP
controllers), and the order in which the DP controller's audio engine and
the AFE port are started. Support 1.20 removes the HDMI device from the
profile until then; the kernel parts (patches 0015, 0020) stay. The SC8180X DSP is
driven through the legacy q6afe interface, which has a single DisplayPort port
(`AFE_PORT_ID_HDMI_OVER_DP_RX`), so audio only goes to the bottom port.

## What the Windows ACPI tables show

From the DSDT of the 16 October 2026 Windows export, decompiled with `iasl`:

- `\_SB.PMGK` (`QCOM049A`) is Qualcomm's standard pmic_glink device; on the
  Surface it gets no messages from the DSP. Its `UPAN` method turns a USB-C
  notification (port, CC orientation, mux, DP pin assignment, HPD, IRQ_HPD)
  into the per-port values `\_SB.UCS0` (`QCOM04A9`) writes to a 6-byte
  shared-memory area at `0x9FF90040` for Qualcomm's USB/PHY driver.
  `UCS0` depends on `\_SB.SSH`, the Surface's SAM.
- The display power configuration lists clocks for both DisplayPort
  controllers (`mdss_dp` and `mdss_dp1`, link, pixel and aux clocks).
- **No device uses a GPIO for the USB-C ports.** None of the Flex 5G's SBU
  mux pins (TLMM 100, 152, 187, 188) appear, and no other GPIO is tied to
  USB. Unlike the Flex 5G (Pericom PI3USB102 SBU muxes on GPIOs), the
  Surface Pro X switches the SBU lines outside the SoC, most likely in the
  USB-C PD controller run by the SAM, so Linux has no SBU mux to drive.

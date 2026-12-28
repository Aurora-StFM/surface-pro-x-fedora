# Hardware findings

Notes on the Surface Pro X (SQ1) hardware.

From the Windows exports of 16 October 2026 (`SurfaceProX-windows-info-20261016-085630.zip` and `-121025.zip`, the second with the Surface driver folders), the decompiled DSDT, the Windows driver INFs and calibration files, the ADSP firmware, and the linux-surface `spx/v6.18.3` device tree.

## Device

| | |
|---|---|
| Model | Surface Pro X, SKU `Surface_Pro_X_1876` (2019, Wi-Fi + LTE) |
| SoC | Microsoft SQ1 (SC8180X), 3.0 GHz, Adreno 685 |
| RAM | 16 GB |
| UEFI | 4.234.140 |
| ACPI DSDT | `QCOMM SDM8180` rev 3 |

Pin numbers match: Windows `\_SB.GIO0` pins are the same as Linux `tlmm` pins. For example, the touch interrupt is pin 122 and the light-sensor interrupt is pin 24 in both the DSDT and the Linux device tree. That means GPIOs from the DSDT can be copied directly.

## Audio: the same design as the Lenovo Yoga C630

This changes the plan the most. The Surface Pro X uses the same audio design as the SDM850 Lenovo Yoga C630, which already has working audio in mainline Linux (`sdm850-lenovo-yoga-c630.dts`).

Evidence:

- **Codec:** a Qualcomm WCD934x ("Aqstic") on SLIMbus. The Windows codec driver `qcauddev8180.inf` says its settings are shared with the 850: *"MinorVersion - 1 for 8998 and 2 for 850 and 8180"*. The settings include the WCD934x DSP (`IsWDSPAvailable`), headset button detection (`IsMBHCReq`), and `SlaveInfo = 2`, which most likely means two speaker amplifiers on the codec's SoundWire bus. The C630 has the same setup: 2 × WSA8810.
- **SLIMbus controller:** the DSDT node `\_SB.ADSP.SLM1` sits at `0x171C0000` with GIC interrupt 0xC3, which is SPI 163. That address and interrupt are exactly the SDM845 `slim-ngd@171c0000`.
- **SLIMbus DMA (BAM):** `0x17184000`, interrupt 0xC4 (SPI 164). This also matches SDM845's `slimbam`.
- **Second SLIMbus:** `SLM2` at `0x17240000`, interrupt 0x143. It is probably the SLIMbus to the Bluetooth/FM chip, which isn't needed for speakers or microphones.
- **Codec device `AUDD`:**
  - reset GPIO: tlmm 143 (the C630 uses tlmm 64)
  - interrupt: `GIO0` pin 0x100 (256), which is outside the 190 TLMM pins (open question 1 below)
  - control bus: SPI on `\_SB.SPI4` = `0x0088C000`, which is `spi3` in `sc8180x.dtsi`, at 24 MHz on chip select 0 (open question 2 below)
- **Speaker protection** is turned on in Windows (`SpeakerProtectionParameters`), and Windows ships tuning files for each audio route: `Speaker_cal.acdb`, `Headset_cal.acdb` and others in `surfaceprox_acsp`. Linux's Qualcomm audio driver doesn't use these files.

### Confirmed by the second export

- **Codec model:** the audio calibration files (`Codec_cal.acdb`, `Speaker_cal.acdb`) name the codec `WCD9340.1.0`, the exact codec the C630 uses.
- **Speakers:** the calibration files list stereo speakers (`SPEAKER_PHONE_SPKR_STEREO`) with current/voltage feedback (`SPEAKER_VI`), which matches two WSA881x smart amplifiers with speaker protection.
- **Microphones:** digital microphones (DMIC 1–6 combinations). They connect to the WCD9340, the same as on the C630.
- **Audio DSP interface:** the `qcadsp8180.mbn` firmware uses APR and the Elite framework (`apr_list.c`, `apr_log.c`, no GPR). Its library maps are named `map_AVS_SHARED_LIBS_845`, so it's the SDM845 audio DSP software line. Linux's `qcom,apr-v2` and q6afe/q6asm/q6adm services are the right choice. This answers open question 3.
- **Codec clock (MCLK):** the power configuration in the DSDT (`\_SB.PEP0`) turns on `PPP_RESOURCE_ID_CXO_BUFFERS_BBCLK2_A` for the codec. That is `RPMH_LN_BB_CLK2`, the same clock `sdm845-wcd9340.dtsi` uses.
- **Codec power:** the same power configuration turns on `LDO14_E` at 1.8 V (1,800,000 µV) for the codec. The Surface Pro X device tree doesn't describe that regulator yet, so a `vreg_l14e_1p8` (ldo14 on PMIC "e") has to be added and used for the `vdd-*` supplies. The C630 uses `vreg_s4a_1p8`.
- **Reset pin:** the codec's `GpioIo` line is tlmm 143. It's output-capable (`IoRestrictionNone`), which fits a reset line; the power configuration has no other GPIO for the codec.
- **Interrupt pin: TLMM 123.** Windows gives some interrupts "direct-connect" numbers above 255. The rule is that 0x100 + 0x40·k selects interrupt k + 1 in `\_SB.GIO0._CRS`. Three devices list their physical pin as well, and all three fit: the lid (0x140 → GIC 0x259 → PDC 89 → GPIO 121, matching its `GpioIo`), the embedded controller (0x1C0 → GIC 0x293 → PDC 112 → GPIO 180, which matches the Linux device tree) and the embedded controller's second line (0x200 → GIC 0x223 → PDC 35 → GPIO 133). For the codec, 0x100 → GIC 0x25B (SPI 571) → PDC 91 → **GPIO 123**. The SDM845 value, TLMM 54, is the touchscreen reset on this device, so it was never an option.
- **Camera module files:** `com.surface.sensormodule.*.bin` are Qualcomm Chromatix files. They contain the sensors' I2C addresses (`slaveAddr`) and power-up sequences, but their format still needs decoding.
- **Modem storage (EFS):** `\_SB.RFS0` gets its memory windows from values UEFI fills in at boot (`RMTB`, `RFMB`, `RFAB`). The DSDT doesn't show where the real EFS data lives, so linux-surface issue #2 stays open.

### What the Linux side needs

Nearly all of this is copying existing SDM845/C630 code:

Implemented in `kernel/patches/0001-arm64-dts-qcom-sc8180x-surface-pro-x-Add-audio-WCD93.patch`, plus a UCM profile in the support package. Neither is tested on hardware yet.

1. **`sc8180x.dtsi`** (the chip description):
   - add `apr` (`qcom,apr-v2`, `apr_audio_svc`) under `remoteproc_adsp` → `glink-edge`, with the q6core, q6afe, q6asm and q6adm audio services, as in `sdm845.dtsi`
   - add the `slimbam` DMA controller at `0x17184000` and `slim-ngd@171c0000`, both with the SDM845 values
   - the SMMU stream IDs differ from SDM845's and still need to be found (open question 4 below)
2. **`sc8180x-surface-pro-x.dts`** (the device description):
   - include `sdm845-wcd9340.dtsi`, or copy it
   - set the codec reset GPIO to tlmm 143
   - add the two speakers on the codec's SoundWire bus, `swm`
   - add the sound card node, based on the C630's
3. **Kernel driver:** add an `sc8180x` compatible string to `sound/soc/qcom/sdm845.c`, or reuse `qcom,sdm845-sndcard`.
4. **User space:** add an ALSA UCM profile based on the C630's in `alsa-ucm-conf`. This also caps the speaker volume, because there's no speaker protection.

### Open questions (the Linux diagnostics run will answer most of these)

1. ~~Codec interrupt.~~ Decoded: TLMM 123 (see above). Still needs to be confirmed on hardware.
2. **SPI or SLIMbus for codec control.** Windows registers the codec on SPI. Linux's `wcd934x` driver controls the codec over SLIMbus, the way the C630 does. The chip supports both, so SLIMbus should work.
3. ~~Audio DSP interface: APR or GPR.~~ Answered: APR (see above).
4. **SMMU stream IDs** for SLIMbus DMA and the audio DSP. These come from trial and error or from the Windows IORT table. Collecting all tables with `acpidump.exe` would help here.

## Cameras

| ACPI device | Sensor | Linux sensor driver |
|---|---|---|
| `\_SB.CAMF` (front) | OmniVision OV5693, `MSHW0180` | `ov5693` (mainline) |
| `\_SB.CAMS` (rear) | OmniVision OV13858, `MSHW0181` | `ov13858` (mainline) |
| `\_SB.CAMI` (IR, Windows Hello) | OmniVision OV7251, `MSHW0182` | `ov7251` (mainline) |

All three sensors already have Linux drivers, and they're the same sensors other Surface models use. What's missing is the SC8180X camera block itself: the ISP is Spectra 390, `\_SB.VFE0`, `\_SB.MPCS`, `\_SB.CAMP`. Mainline has no `camss` support for SC8180X; the closest supported chips are SM8250 and SC8280XP. The sensors' I2C addresses and power-up steps are in Windows tuning files (`com.surface.sensormodule.*.bin`) rather than in the DSDT. Cameras are still the hardest item.

## Other devices

- **Light sensor:** `MSHW0184` at I2C2 address 0x39, interrupt tlmm 24. This matches the device tree's TODO note that it's an AMS TCS3430 rather than the APDS9960 the tree describes. Mainline Linux has no TCS3430 driver. It would be a small new IIO driver.
- **Touch and pen:** `MSHW0134` on `\_SB.SPI2`, interrupt tlmm 122, with a reset line on the PMIC GPIO controller. This already matches the device tree (`hid-over-spi`). Multitouch only needs iptsd.
- **LTE:** a Snapdragon X24 modem built into the SoC (`\_SB.AMSS`). Linux can already start the modem's processor, because WiFi runs through it. The cellular side additionally needs ModemManager over QRTR, and probably the real modem data partitions (EFS), see linux-surface issue #2.
- **Second SSD PCIe link:** `\_SB.PCI0/PCI2/PCI3` are the PCIe controllers; this matches the device tree's TODO note about the two-PHY setup.

## Windows export script fixes made after this run

- **Zip paths:** the zip is now built with forward slashes. Windows PowerShell 5.1's `Compress-Archive` stored backslashes, so other systems extracted every file as one flat name.
- **Driver folders:** `surfaceprox_*`, `surfacelightsensor*` and `surfacedigitizer*` are now copied. Running it again collects the codec config, the speaker calibration files and the camera tuning folders, which this run missed.

## Audio bring-up log (16 Oct 2026, kernel 6.18.3-2)

- ADSP firmware `qcadsp8180.mbn` boots when started after the root filesystem is mounted: "remote processor adsp is now up", APR services 4:3, 4:4, 4:7 and 4:8 appear, and the q6asm DAIs join an IOMMU group. APR is confirmed.
- With `slim_qcom_ngd_ctrl` unloaded, the ADSP runs stably.
- With it loaded, the machine hard-locks right after the PDR "audio_pd" up indication. The lockup comes when the NGD driver brings up the controller after the QMI handshake, before any SLIMbus error is printed.
- Kernel 6.18.3-3 adds step logging (`spx-dbg:`) and the `spx_stop` module parameter to find the exact step.
- Kernel 6.18.3-3 results:
  - QMI select-instance (ADSP as master) and the power request both succeed.
  - The SLIMbus registers are readable: the version register is 0x02020000 (NGD v2.2), NGD_STATUS is 0x0000040c, and the NGD config register is 0.
  - The lockup happens in `qcom_slim_ngd_init_dma` (BAM at 0x17184000).
- Kernel 6.18.3-4 logs every BAM pipe register access to tell a blocked register from a DMA/IOMMU fault.
- 6.18.3-4 results:
  - The BAM pipe 3 registers are all accessible, and the pipe enables.
  - No master-capability message ever arrives over RX DMA.
  - The machine locks up either during the RX DMA start or on the later pipe teardown. This points at DMA through the SMMU with the wrong stream ID.
- Stream IDs: SM8150, the same generation as SC8180X with identical PCIe SIDs, uses 0x1b23-0x1b25 for its ADSP fastrpc banks. SDM845 uses 0x1823/0x1824. The LPASS SIDs therefore look shifted from 0x18xx to 0x1bxx, so the patch now uses 0x1b06 for SLIMbus/BAM and 0x1b21 for q6asm. Both are still unverified on hardware.
- 0x1b06 also locks up. The Windows IORT (18 Oct dump) gives the real IDs. Node `\_SB.ADSP.SLM1.ADCM` maps:
  - 0x1b21
  - 0x1b46
  - 0x1b4d-0x1b51
  - 0x1b53
  - 0x1b58
  - 0x1b5c-0x1b5e

  This matches the downstream SM8150 layout: slim_aud 0x1b46 / 0x1b4d / 0x1b50, slim_qca 0x1b53, audio ION 0x1b21. The patch now gives slimbam and slim-ngd 0x1b46 + 0x1b4d-0x1b51, and q6asm 0x1b21.
- Other IORT mappings, for later:
  - ADSP fastrpc 0x1b23-0x1b25 (`\_SB.ARPC`)
  - USB audio offload 0x1b2f (`\_SB.USBA`)
  - QUP 0x4c3 / 0x603 / 0x7a3
  - IPA 0x520-0x522
- **Audio works** (18 Oct 2026) with the IORT stream IDs. The path is now confirmed:
  - SLIMbus master capability is received.
  - wcd934x is found: chip id 0x108 / minor 0x1, version 0x401.
  - The WSA881x speakers enumerate on the codec's SoundWire bus.
  - Playback works through q6asm.
- Open issues:
  - Speaker level is very low at maximum.
  - MBHC reports "MONO plug type detected" with ramp errors at probe, which may mean a false jack detection.
  - The first stream gets "Memory_map_regions failed", then later ones work.
  - The WSA881x speakers go UNATTACHED/reattach around stream stop.
- The WSA881x speaker amplifiers runtime-suspend after each stream (log: "Slave N state check1: UNATTACHED"). Once, the left amplifier (sdw ...:00:3) failed to resume: `snd_soc_pcm_component_pm_runtime_get` returned -22 and all playback failed while the ADSP was still running. Support 1.7 forbids runtime PM on the amplifiers through udev. Pops come only from the right amplifier. Swapped SD_N GPIOs (wcdgpio 1/2) compared with the C630 are still a candidate cause.
- WSA881x live register read (regmap debugfs cache_bypass, during playback, 18 Oct):
  - Left (sdw ...:00:3) has the rev 2.0 init sequence applied: BIAS_INT 0x5f, BOOST_PRESET_OUT1 0xb7, BONGO_RESRV 0x5e/0x07.
  - Right (...:00:4) still has reset values there (0x00, 0x77, 0xb2/0x05). The init patch was not re-applied after a re-attach, which is a likely cause of the right-only pops and buzzing.
  - Both amplifiers otherwise show PA on (DRV_EN 0xfc), DRV_GAIN 0x09 (18 dB), boost enabled (0x98), DAC on, and no INTR_STATUS flags. The amplifier side looks configured, so the low level probably comes from upstream (digital data level).
- One "SWR Port collision detected" and some "SWR CMD error"s at the first stream start, not on later starts.
- Raising "RX7/RX8 Digital Volume" by +16 dB makes playback audible but crackly and "dirty". The data arriving at the codec or the amplifiers is corrupted, not just low in level. Suspects:
  - the SLIMbus sample width/packing between this ADSP firmware and the codec (test with snd_soc_sdm845.be_bits=24, kernel 6.18.3-5)
  - SoundWire port timing (port collision seen once)
- 18 Oct 2026, kernel 6.18.3-6: every SLIMbus width combination other than 16/16 hangs playback, with no audio and no DSP error:
  - DSP 24 / codec 16
  - DSP 16 / codec 24
  - both 24
  
  16/16 plays but very quietly. The width mismatch theory is therefore unconfirmed; 16/16 is the only consistent configuration.
- Swapping the WSA SD_N GPIOs made things worse (init failures, write overflows, reversed attach order). The C630 assignment (left wcdgpio 1, right wcdgpio 2) is correct.
- Keeping the codec's SoundWire master out of runtime PM (`wcd934x-soundwire*/power/control = on`) stops the WSA UNATTACHED/re-attach cycles.
- Open issue: speaker output is about 40-50 dB too low at the WSA input, and coarse when digitally boosted. Not explained by PA gain, the compander or the boost. Remaining suspects: SoundWire frame/port parameters (port collision and CMD errors seen) and DSP-side processing (no ACDB calibration).

## Bluetooth

- The WCN3998 (QCA, SoC version 0x40010224) loads crbtfw01.tlv and crnv01.bin fine, but it has no public BD address. `btmgmt info` lists 0 controllers and bluetoothctl reports "No default controller available".
- Setting an address with `btmgmt --index 0 public-addr` makes it work (confirmed 18 Oct 2026).
- Support 1.7 does this at boot through a udev rule and the oneshot surface-pro-x-bt-address.service. The address comes from /etc/surface-pro-x/bluetooth-address, or is derived from /etc/machine-id as a locally administered unicast address.
- The cleaner long-term fix would be a `local-bd-address` in the device tree filled by the bootloader, but the Surface UEFI doesn't do that.

## Quick checks of the linux-surface "to be done" list (18 Oct 2026, SQ1 with LTE)

| Issue | Result |
|---|---|
| #29 Suspend | `s2idle` only (`mem_sleep: [s2idle]`). Suspend and resume work. |
| #41 UEFI ResetSystem | Reboot and power-off both work, many times over. |
| #37 TrEE | qseecom 0x1401001 found, `qcom.tz.uefisecapp` client set up, efivarfs mounted rw with 96 variables. UEFI variable access works. |
| #38 Sensors | `apds9960` (ambient light/proximity) shows up as an IIO device, but `monitor-sensor` reports nothing. The motion sensors live behind the SLPI sensor DSP, which has no remoteproc node. |
| #23 Cameras | No video or media devices; CAMSS and the sensors are not in the device tree. |
| #27 External displays | Only eDP-1; the DP controllers are disabled in the device tree. |
| #22 LTE | The modem DSP runs and offers a full QMI set over QRTR: WDS 1, NAS 3, DMS 2, UIM 11, WMS 5, Voice 9, IPA control 49, Location 16. ModemManager finds no modem: there is no QRTR control port or IPA data path yet. |
| #39 GPS | The modem offers the QMI Location service (16, "PDS v2"). |

## Sensors (SLPI), from the Windows driver store (19 Oct 2026)

- **Windows reads:** accelerometer, gyroscope, compass/magnetometer, inclinometer, orientation and light, all through `\_SB.SEN2` (QCOM049F, "All-Ways Aware Hub"). The ambient light sensor is `\_SB.I2C2.ACSD` (MSHW0184, the apds9960 on i2c2, which Linux already sees).
- **Chips,** from the `surfaceprox_sensorsconfig` registry JSONs:
  - ST LSM6DSO (accelerometer and gyroscope)
  - AKM AK991x (magnetometer)
  - ADI ADUX1080 (display-side proximity)
- **Firmware:** `qcslpi8180.mbn` from `surfaceprox_subextscss`. It is a relocatable ELF (segment flags bit 27) spanning 0x97300000-0x98700000 (20 MiB), the same as SM8150's `slpi_mem`. The Surface DT already reserves `scss_mem` at 0x99000000 with exactly that size, so the image is loaded there.
- **Device tree:** `0004-…-Add-SLPI-sensor-DSP.patch` adds `remoteproc_slpi` at 0x02400000 using the SM8150 wiring:
  - wdog SPI 494, glink SPI 170, apss_shared 24
  - LCX/LMX power domains
  - smp2p-slpi already present in sc8180x.dtsi, with the same SPI 172 and mbox 26 as SM8150
  
  The SM8150 ADSP/CDSP wiring is identical in sc8180x.dtsi, which supports this assumption. fastrpc is left out until the DSP boots.
- **Plan after the DSP boots:** fastrpc (sdsp), then hexagonrpcd serving the sensor registry/config JSONs, then libssc + iio-sensor-proxy, as postmarketOS does on SDM845 phones.
- **19 Oct 2026, the SLPI boots.** "remote processor slpi is now up" with the 0004 DT and the firmware loaded into scss_mem. No freeze, and the other DSPs are unaffected.
  - qrtr node 9 offers service 400 (Snapdragon Sensor Core) and 4100, plus the usual SSCTL, servreg, TMD and CoreSight services.
  - The IORT entry `\_SB.SEN1` maps 0x5a1-0x5a3, identical to SM8150's sdsp fastrpc compute banks, so 0004 now adds the sdsp fastrpc node with those IDs. CONFIG_QCOM_FASTRPC=m was added to fedora.config.
  - Next: hexagonrpcd on /dev/fastrpc-sdsp to serve the sensor registry/config JSONs from the Windows package, then libssc and iio-sensor-proxy (ssc).
- **19 Oct 2026, the IMU works on Linux.** Setup:
  - SLPI running
  - hexagonrpcd (linux-msm/hexagonrpc 0.5) on /dev/fastrpc-sdsp with `-d sdsp -s`
  - root /usr/share/qcom/sc8180x/Microsoft/SurfaceProX containing:
    - sensors/config/ (the Windows JSONs and config_list.txt)
    - an empty sensors/registry/
    - socinfo/ (hw_platform CLS, soc_id 340, … from the Windows package)
  
  `libssc` 0.4.4 `ssccli`:
  - accelerometer: |g| about 9.8 m/s², follows tilt
  - magnetometer: about 128 µT, uncalibrated
  - proximity and light: "Unable to initialize … UNKNOWN". The ALS is the apds9960 on i2c2, not on the SSC. The ADUX1080 isn't reachable through libssc's proximity type yet.
  
  The SLPI parses the configs and repeatedly tries to write registry files under /persist/sensors/registry/registry/ (hexagonrpcd is read-only), but the sensors work from its in-memory registry anyway.
- **Next:** iio-sensor-proxy built with libssc support (screen rotation in KDE), a hexagonrpcd service, SLPI autostart, and packaging (hexagonrpc, libssc) in the kit.

## Touchscreen and pen (iptsd)

- Digitizer: `hid-over-spi` on spi0.0 (SPI1, IRQ GPIO 122), HID ID `001C:045E:0996`, exposed as one hidraw node plus several `spi 045E:0996` input devices (single-touch fallback mode, including a "Stylus" one).
- iptsd 3.1.1 (built as an RPM on the device) recognises it, reads the screen size from the device's metadata and runs in touchscreen mode. It creates "IPTSD Virtual Touchscreen/Stylus 045E:0996" uinput devices on the virtual bus (0x06).
- With iptsd running, the native single-touch devices still deliver events, so every contact was counted twice. Fixed by `LIBINPUT_IGNORE_DEVICE` on the bus 0x1c event devices.
- spi-hid powers the digitizer down on the last close and, on the next open, rejects raw requests (`spi_hid_ll_raw_request called in unready state`, -ENODEV) until the digitizer has answered its reset. iptsd and `iptsd-check-device` send `HIDIOCGFEATURE` straight after opening, so:
  - iptsd's udev check fails at boot, its `iptsd@.service` is never started, and the `dev-hidrawN.device` unit is not registered (starting `iptsd@` by hand stops immediately because of `BindsTo=`).
  - It only worked at first because libinput kept the native input devices open; hiding them removed that.
  - Workaround: `surface-pro-x-touch@.service` holds the hidraw node open, waits for `/sys/bus/spi/devices/spi0.0/ready`, then execs iptsd. Kernel patch 0005 makes spi-hid wait up to 2 s for ready.
- Stopping iptsd switches the digitizer back to single-touch mode. Running two iptsd instances on the same node made the digitizer send reports larger than the driver's buffer (`Bad body length 211 > 124`), after which spi-hid needed a power cycle (a warm reboot was not enough at least once).

## Lid switch (Type Cover closed)

- ACPI: `\_SB.LID0` (PNP0C0D). `_LID` returns `\_SB.GIO0.LIDR`, a GpioIo read of TLMM pin 0x79 (121), no pull; 1 = open. The change interrupt is `_AEI` pin 0x140 (edge, both, SharedAndWake), whose `_EVT` re-reads LIDR and notifies LID0.
- Same pin as the SC8180X reference design and the Lenovo Flex 5G (both use `gpio-keys` with `SW_LID` on `&tlmm 121 GPIO_ACTIVE_LOW`). GPIO 121 has a PDC wake mapping (PDC 89), so it can wake from suspend.
- Kernel patch 0006 adds that `gpio-keys` node (wake on open: `EV_ACT_DEASSERTED`).
- Test with the DTB alone: the `Lid` input device appears and GPIO 121 follows the cover (`high` open, `low` closed; the Type Cover's own KIP state reads `closed` at the same time), but no `SW_LID` events arrive. `/proc/interrupts` showed one interrupt per close/open cycle: GPIO 121 is routed through the PDC as a wake interrupt, and the SC8180X PDC (like SM8150/SDM845) only triggers on one edge of a dual-edge interrupt. pinctrl-sc8180x lacks `wakeirq_dual_edge_errata`, which makes pinctrl-msm switch the PDC polarity after each edge. Kernel patch 0007 sets it.

## Speaker level, 24 Oct 2026 (kernel 6.18.3-8)

- Codec pins (WCD gpiochip, 5 lines; 1 and 2 are the WSA SD_N lines) 0, 3 and 4 set high during playback: no change. The Flex 5G's "speaker battery via wcdgpio 4" switch is not what's missing here.
- Register dump during playback (tools/audio-dump.sh):
  - SoundWire: frame 48x16, master and slave port parameters agree (DP1 DAC, DP2 COMP, DP3 BOOST per amplifier, C630 values). Both amplifiers have DAC/COMP/BOOST ports on, PA 12 dB, smart boost preset 7.5 V.
  - Codec RX7/RX8: interpolators on at 48 kHz, digital volumes 0 dB, compander on, smart boost enabled in RX7/8_RX_PATH_CFG1 bit 0, **but CDC_BOOST0/1_BOOST_PATH_CTL (0x0c19/0x0c21) read 0x00**. The DAPM supply "SBOOSTn_CLK" in wcd934x.c uses bit 0; the clock enable is bit 4 (WCD934X_BOOST_PATH_CLK_EN_MASK, and the same block in lpass-wsa-macro enables BIT(4)). Kernel patch 0008 fixes the bit.
  - Reads from the WSA881x over SoundWire fail in this boot ("read FIFO underflow", "SWR CMD error", once "bus clash"), and the first stream prepare failed once ("DPN_PortCtrl register write failed", -5) before a retry worked. Writes are not acknowledged either, so configuration writes may be lost. Second open issue after 0008.
- **Cause of the low level found (24 Oct):** `speaker-test -D plughw:0,0` (S16_LE) plays at full, normal volume. PipeWire opened the same PCM with S24_LE (q6asm-dai offers S16_LE and S24_LE). This DSP firmware evidently treats the S24_LE container differently from the driver's assumption (the level drop is about 8 bits, -48 dB, with the coarse, crackly sound of the remaining low bits). Forcing PipeWire to S16LE (WirePlumber `audio.format`) gives normal levels. Support 1.9 ships that rule. A kernel-side fix would be to drop S24_LE from q6asm-dai for this platform or to send the 24-bit media format the firmware expects; not done.

## Graphics: GTK 4 corruption (24 Oct 2026, fixed in kernel -35)

**Fixed (26 Dec 2026):** with kernel -35 (patches 0042 and 0043) GTK 4 apps on Vulkan and Vesktop all draw correctly, with no `GSK_RENDERER` or `TU_DEBUG` override. The notes below are the history.


- GTK 4.22.5 apps (e.g. Riff) draw with torn, displaced tiles. GTK 4 defaults to its Vulkan renderer; the device is "Turnip Adreno (TM) 680", Mesa 26.2.5. With `GSK_RENDERER=ngl` (OpenGL, freedreno "FD680", GL 4.6) they render correctly. Qt/KDE apps use OpenGL and were never affected.
- `TU_DEBUG=sysmem` (turnip renders without GMEM tiling) also fixes GTK 4 with Vulkan; `TU_DEBUG=noubwc` does not. So the corruption comes from turnip's GMEM/bin rendering on the a680. Worth reporting to Mesa.
- A system-wide `GSK_RENDERER=ngl` (environment.d) was tried and taken out again: media playback stopped working at the same time (not yet confirmed as the cause).
- Vesktop (Electron, Flatpak) shows the same kind of displaced tiles in the server banner. Not fixed by `FD_MESA_DEBUG=noubwc`/`nogmem`, `TU_DEBUG=sysmem` or `--disable-gpu-rasterization`; `--disable-gpu-compositing` fixes it but is very slow. Next to try: `--disable-features=WaylandOverlayDelegation`, `--ozone-platform=x11`.
- **Likely cause (Dec 2026):** the kernel tells the GPU (`UCHE_GMEM_RANGE_MIN`) and Mesa (`MSM_PARAM_GMEM_BASE`) that the a680's GMEM starts at 1 MiB; on the a680 it starts at 0, like on newer Adrenos. Val Packett found this through the same turnip corruption (Mesa work item 15349). Kernel -35 adds the fix (patch 0042, via Googlebook OS for the Surface Pro X), plus patch 0043: the GPU used UBWC `highest_bank_bit` 15 where the SC8180X UBWC table (and the display) use 16, which corrupts GPU-rendered UBWC buffers shown directly on screen (boot warning `Inconclusive highest_bank_bit value: 15 (GPU) vs 16 (UBWC_CFG)`). Confirmed on the Surface on 26 Dec 2026: every rendering problem below, Vesktop included, is gone.

## Silent playback through PipeWire (24 Oct 2026)

- After the big system update, all players hung or stayed silent. Direct ALSA playback (`aplay`, also with mmap and 512-frame periods) was audible; PipeWire's stream ran (hw_ptr advancing) but silent.
- Mixer diff with/without PipeWire: `RX INT7_1 MIX1 INP0` and `RX INT8_1 MIX1 INP0` go from RX0/RX1 to ZERO when PipeWire runs. The card reports `Headphone Jack` and `Headset Mic Jack` as plugged in (MBHC false detection, "MONO plug type detected" at boot; the Surface Pro X has no jack). PipeWire prefers the Headphones device (priority 200), and switching away from Speaker runs the wcd934x SpeakerDisableSeq, which disconnects the speaker interpolators.
- Support 1.10 removes the Headphones and headset Mic devices from the UCM profile. Follow-up: stop MBHC from reporting a jack in the first place (device tree/driver), then add the built-in microphones.
- The `Memory_map_regions failed` / `command[0x10dac] not expecting rsp` (ASM_DATA_CMD_READ_V2) messages came from PipeWire opening the headset-mic capture stream on that phantom jack.
- Second cause of silent apps: Fedora's WirePlumber now routes app streams through media-role loopback sinks ("Multimedia", "Notification", ...; `media-role-nodes.conf`). The "Multimedia" one was muted, so Firefox played silently while KDE's speaker test (which goes to the device directly) worked. Unmuting it / setting it to 100 % in the KDE volume applet fixed Firefox.
- The system-wide `GSK_RENDERER=ngl` turned out not to be involved in the playback problem; per-app `flatpak override --user --env=GSK_RENDERER=ngl <app>` is the simplest way to keep GTK 4 apps on OpenGL.

## Sleep with audio running (25 Oct 2026)

- s2idle suspend works with the ADSP stopped (resume fine; the SLPI restarts itself on resume). With the ADSP running, the journal ends at "PM: suspend entry (s2idle)" and the machine can't be woken.
- Workaround in support 1.10: a systemd-sleep hook stops the user PipeWire units and the ADSP before suspend, and after resume restarts the ADSP, absorbs the failing first stream with a short aplay, and starts PipeWire again (in the background via systemd-run).
- Stopping the ADSP at runtime (`echo stop > .../state`) deadlocks: `qcom_slim_ngd_ssr_pdr_notify()` holds `tx_lock` while `qcom_slim_ngd_down()` reports the codec absent; the codec teardown (`wcd_mbhc_deinit` → `free_irq` → regmap write over SLIMbus) calls `qcom_slim_ngd_xfer_msg()`, which takes `tx_lock` again ("task tee is blocked on a mutex likely owned by task tee"). Kernel patch 0009 sets the DOWN state under the lock but tears down outside it, and makes transfers fail with -ENETDOWN while DOWN. The first version (kernel-spx 6.18.3-10) refused transfers whenever the state was DOWN, which also blocked the capability exchange at ADSP start ("SLIM: capability TX failed:-100", no sound card). 6.18.3-11 uses a separate teardown flag instead. The sleep hook needs 6.18.3-11 or later.
- With kernel 6.18.3-11 and the hook active, sleep and wake work. After the ADSP restart the codec comes back, but the sound card isn't assembled again (one "ASoC: CODEC DAI ... not registered" attempt, nothing deferred, no retry). Unbinding and binding the card driver (`/sys/bus/platform/drivers/msm-snd-sdm845`, device `sound`) brings it back. Support 1.11 and `start-audio.sh` do that automatically when the card is missing.
- Support 1.11 still hung on the next test: screen off, keyboard backlight on. The journal showed "Freezing user space processes failed after 20 seconds" with `surface-pro-x-audio-sleep` in D state in `wcd934x_slim_status` (`slim_report_absent` during `rproc_shutdown`), then systemd-sleep retrying suspend over and over. Cause: systemd-sleep freezes `user.slice` *before* it runs system-sleep hooks, so the hook's `systemctl --user stop pipewire…` couldn't work. PipeWire kept `/dev/snd/*` open, and the codec removal on ADSP stop takes the sound card down, which waits for all open card files. Support 1.12 moves this to `surface-pro-x-audio-sleep.service` (`Before=sleep.target`, `StopWhenUnneeded=yes`, ExecStart stops, ExecStop restores after resume), which runs while user sessions are still live, and closes any remaining `/dev/snd` users before stopping the ADSP.

## Touch after sleep (25 Oct 2026)

- After resume spi-hid logs "Failed to receive header: -108" and runs its error handler (device reset). The touchscreen comes back in single-touch mode while iptsd keeps running, so multitouch is lost. Restarting iptsd switches it back. Support 1.13 adds `surface-pro-x-touch-resume.service` (same `Before=sleep.target` / `StopWhenUnneeded` pattern as the audio sleep service) that restarts `surface-pro-x-touch@*` after resume.

## Ambient light sensor (26 Oct 2026)

- i2c0 0x39 reports chip ID 0xdc (REVID 0x41): an AMS TCS3430, as the Windows data (MSHW0184) suggested, not the APDS9960 in the device tree. apds9960 bound anyway (similar register map: ENABLE 0x80, ATIME 0x81, data from 0x94) but every value read 0; it also writes APDS-only registers (0x8e/0x8f, gesture block) that are reserved on the TCS3430.
- Set up by hand with datasheet defaults (CFG3 0x0c, AZ_CONFIG 0x7f, 16x gain, 100 ms, PON+AEN) the chip works: indoors X/Y/Z/IR read only 0-2 counts (dark ink in front of the sensor), a lamp gives ~1000-1700. `tools/als-test.sh` does this test.
- Kernel patch 0010 (6.18.3-12) adds a `tcs3430` IIO driver: `in_illuminance_input` from Y with autogain 1x-128x at 200 ms, raw X/Y/Z/IR, and a `lux_coef` module parameter (default 20000, lux = Y * coef / (gain * t_ms)) for calibration against a reference lux meter.

## Battery power reading and the EC modes (14 Dec 2026)

- The battery's power reading (`power_now`, from the EC through surface_battery; the driver caches it for only 1 s) lags the real draw. At idle the EC updated it only every 10-30 s; after a load step it moved in steps, then smoothly, and took about 30 s to settle (decay half-life about 10 s). Runs shorter than a minute under-read the load badly (4 fast cores at 3 GHz looked like +0.6 W). `tools/power-measure.sh` now runs each test for minutes and averages only after the first 60 s.
- Idle on battery with the screen at brightness 2662: about 5.5-6.1 W. 8 cores busy (`yes`): about 8.8 W.
- The EC modes (platform profile low-power, balanced, performance) made no difference under 150 s of all 8 cores flat out: the same work (43-44 xz jobs), about 9.7 W, the fast cores at 2995 MHz throughout with no throttling, at most 49 C.


## Boot time (15 Dec 2026)

- Boot took about 55 s from power-on to the desktop: GRUB's 5 s menu, about 29 s of kernel, initramfs and system services, then the Plasma session.
- In the initramfs and again in the main system, `systemd-udev-trigger` runs for about 7-8 s (in the initramfs it used 6.5 s of CPU over 7.9 s); the first drivers only load at its end. Cause not known yet.
- The display driver (msm) only took over at about 24.5 s, right after `llcc-qcom` (the system cache driver, which the GPU part of msm needs) loaded from the main system: msm.ko was in the initramfs, llcc-qcom and the GPU firmware weren't. Until then the screen stayed on efifb, Plymouth had no DRM device and showed nothing, and after the handover the panel drifted grey ("vinegar" blotches) until the session drew. Support 1.23 adds llcc-qcom and the GPU firmware to the initramfs.
- The msm fbdev console logs `fb0: sys_imageblit: framebuffer is not in virtual address space`.

## Sleep fixes from Googlebook OS (17 Dec 2026)

[Googlebook OS for the Surface Pro X](https://github.com/lhf1a/googlebookos_surface_pro_x)
(Android 17 on a 6.18 kernel, booted at EL2) documents its s2idle fixes in
`docs/SUSPEND.md`. Kernel -23 carries the ones that apply to us unchanged
(their patch numbers in brackets):

- 0023 (0013): keep the MM0 BCM vote alive; the AOSS can deadlock when display and video withdraw their bus votes in s2idle. A candidate for our long-sleep hang.
- 0024 (0014): `use_rpm` for gcc-sc8180x, so CX stays on while GCC is active.
- 0025 (0019): `skip_retention_level` for MMCX; cmd-db's minimum for MMCX is LOW_SVS (0x40), and powering a GDSC back on at RETENTION left the display subsystem in a runtime PM error state.
- 0026 (0016): SPMI interrupt through the PDC (pin 1 = GIC SPI 481, the same line), so PMIC interrupts such as the power button can wake from s2idle.
- 0027 (0003): FastRPC invokes wait freezably, so hexagonrpcd isn't woken with -ERESTARTSYS and its invoke replayed after resume.
- 0028 (0007): timerfd's resume work on `system_freezable_wq`, so brief s2idle wakeups don't abort the suspend through EPOLLWAKEUP.

Kernel -24 adds two more:

- 0029 (0008): dispcc's MDP clock isn't parked when the clock controller registers (`clk_rcg2_shared_no_init_park_ops`), so the firmware's scanout keeps running until msm's first modeset instead of the panel going without a picture at the handover.
- 0030 (0017): `opp-peak-kBps` for each GPU OPP. The GPU had its `gfx-mem` interconnect path but voted no DDR bandwidth at any frequency, because the OPP core only takes the path when the OPPs list bandwidth.

Not taken yet: their UCSI fix (0015) doesn't apply to our tree; their Venus driver (Iris1) starts the video firmware without TrustZone, which needs EL2.

## Idle power: the deep states (26 Dec 2026, kernel -39)

`tools/power-states.py --idle 300` on battery, screen on, nothing touched:
3.6 W on average.

- PSCI: the firmware supports OS-initiated mode (OSI) and refuses
  platform-coordinated mode (`failed to set PC mode: -3`, harmless); cpuidle
  then sets up the CPU PM domain topology in OSI mode, so Linux can ask for
  the cluster and AOSS states.
- Cores power down well: the small cores spent 74% of the time in
  `cpu-sleep-0-0`, the big cores 67.5% in `cpu-sleep-1-0`.
- The cluster almost never powers down: 0.9 s of 300 s in its two states
  (cluster off, AOSS sleep), and more attempts rejected than entered.
- The AOSS never slept: `qcom_stats` aosd, cxsd and ddr all at 0 since boot.
- Wake-ups that stop the cluster from staying down (it needs all 8 cores
  idle for over 6 ms): about 2,060 function-call IPIs/s, 495 IRQ-work
  IPIs/s, 2,235 timer ticks/s across the cores, 479 RPMh requests/s, and the
  GPU and display interrupts at about 60/s each, so the screen was redrawn
  every frame while nothing changed.
- Runtime PM keeps the GPU, GMU, display, DisplayPort controller, video core
  and one PCIe controller active.
- `qcom_stats`' per-subsystem files (adsp, apss, ...) trigger
  `WARN_ON(item >= item_count)` in `qcom_smem_get()` (smem.c:693) on every
  read: the Surface's SMEM has fewer items than the driver's table expects.
  Harmless; the tool reads only aosd, cxsd and ddr.
- Kernel -40 turns on event tracing so `--ipi` can name the code sending the
  function-call IPIs.
- `--watch` (per second, only Firefox and a terminal open): screen on,
  about 2,000 function-call IPIs, 400 IRQ-work IPIs, 400 RPMh requests,
  GPU and display at 60 (a full redraw every frame), cluster entered about
  12 times and rejected about 40. With the screen off (`kscreen-doctor
  --dpms off`): 30-400 function-call IPIs, under 60 RPMh requests, GPU and
  display at 0, cluster entered 20-30 times. With Firefox closed and the
  screen on: GPU and display at 2-4, function-call IPIs 130-370, cluster
  entered about 25 times; opening Firefox again brought back 60 redraws a
  second. So Firefox keeps the compositor redrawing at 60 Hz while nothing
  changes, and most of the wake-ups (IPIs, IRQ work, RPMh requests) come
  with those frames.
- Screen off (`kscreen-doctor --dpms off`), 300 s: about 1.4 W (one coarse
  battery step). Cores powered down 94-95% of the time, and the cluster in
  its deepest state (S1, the AOSS-sleep request) for 195 s, but `aosd`,
  `cxsd` and `ddr` stayed at 0 since boot, also across a short s2idle sleep:
  the AOSS never sleeps, so something outside the CPUs keeps CX or XO up.
  Still active: the GCC and video clock controllers, PCIe (NVMe) and the
  video core (kept powered since kernel -39). Remaining wake-ups: about 300
  function-call IPIs/s and about 50 NVMe interrupts/s (Firefox was open).
- Screen off, video core not loaded, Firefox closed, 300 s: about 1.7 W
  (coarse). Cluster in S1 for 257 s; function-call IPIs down to 49/s, RPMh
  requests 2.6/s. Still `aosd`, `cxsd`, `ddr` at 0. DSP stats: `slpi` asleep
  the whole time (and 1,192 sleeps since boot), `adsp` and `cdsp` not running
  (audio not started; no CDSP firmware), `modem` 0 sleeps since boot. The
  WCN3990 Wi-Fi firmware runs on the modem subsystem, so with Wi-Fi on the
  modem never sleeps, and the AOSS can't sleep while any subsystem is awake.
  Only GCC and PCIe (NVMe) stay runtime-active.
- `tools/modem-sleep-test.sh` (screen off, 2 min each): with the Wi-Fi
  radio off, and again with the modem processor stopped, `aosd`, `cxsd` and
  `ddr` stayed at 0. The modem isn't what keeps the AOSS awake (its counter
  went from 0 to 2 when it stopped, so the SMEM counters do update). Wi-Fi
  power saving was on. Restarting the modem leaves ath10k_snoc without
  Wi-Fi until a reboot. Left awake: GCC (a runtime-PM device that holds a CX
  vote since patch 0024) and the PCIe controller for the NVMe drive, both of
  which normally only let go in system sleep.
- `power-states.py --sleep`, 638 s in s2idle (video core not loaded,
  Wi-Fi taken down by NetworkManager): 3.6 W, while awake with the screen
  off was 1.4-1.7 W. Each core entered its deepest s2idle state about once
  and stayed there (the s2idle time counters stay near 0 because
  sched_clock stops while all CPUs are frozen), so the CPUs sleep fine, but
  `aosd`, `cxsd` and `ddr` stayed at 0. The CPU frequency driver's DDR votes
  use the active-only tag (3), so they drop by themselves. The kit boots with
  `clk_ignore_unused`, so clocks the boot firmware left running are never
  switched off; `tools/power-leftovers.sh` lists them, with the power
  domains, regulators and bus votes that are on. Googlebook OS (which boots
  with `pd_ignore_unused`) also switches off the unused UFS GDSCs at GCC
  probe (its patch 0018).
- `tools/power-leftovers.sh` (awake, screen on): power domains on with no
  device: `ufs_phy_gdsc`, `ufs_card_2_gdsc` (the Surface has no UFS) and
  `pcie_0_gdsc`, `pcie_1_gdsc`, `pcie_3_gdsc` (only PCIe 2, the NVMe drive,
  is used), all children of CX. Clocks left running by the boot firmware
  (kept by `clk_ignore_unused`): the UFS clocks (300 MHz AXI, ICE, UniPro),
  the PCIe 0 and 3 clocks, the reference-clock enables for UFS and PCIe
  0/1/3 and the PCIe 0/1/3 PHY refgen clocks, QSPI, SDCC2, QUP wrap1 SE4,
  the NPU AXI source, the boot ROM and CPR clocks, and a few display clocks
  (eDP GTC, RSCC, byte dividers). Linux only switches off a domain in system
  sleep when it suspends the domain's devices, so device-less domains that
  are on stay on, keep CX up and the AOSS can't sleep: the likely reason for
  `aosd` 0. Googlebook OS collapses the unused UFS GDSCs at GCC probe.
  Also: the three USB controllers vote 1 GB/s average, 2.5 GB/s peak to DDR
  each (always tag) while awake. In `clk_summary`, clocks without an enable
  op (RPMh buffers, PHY clocks, sleep_clk, cpufreq) always show hardware
  enable `Y`; only gcc/dispcc clocks can be read back.
- Nearly every interconnect node shows avg/peak `2147483647` (INT_MAX), also
  nodes nothing uses (`slv_qhs_venus_cfg`, `mas_qxm_venus0`): the boot-time
  "keep everything at maximum" vote that `icc_sync_state()` only drops once
  every consumer of the provider has probed. Boot-on GDSCs stay on for the
  same reason (`genpd->stay_on` until the GCC's `sync_state`). So
  sync_state never ran for the interconnects or GCC. `fw_devlink.sync_state=
  timeout` alone did nothing (no "Forcing sync_state()" messages): in this
  kernel `fw_devlink_probing_done()`, which forces or reports pending
  sync_states, only runs from the deferred-probe timeout, and with modules
  `deferred_probe_timeout` defaults to -1 (never). The sleep in that boot
  read 1.5 W from 75% charge; the earlier 3.5-4.7 W sleeps started at
  95-100%, where the EC's energy estimate falls fast, so they likely
  overstate it.
- The blockers (`/sys/class/devlink/*` links in state `available`: the
  supplier is bound, the consumer never is): the video core
  (`aa00000.video-codec`, its driver declines without the opt-in) holds GCC,
  rpmhpd (`18200000.rsc:power-controller`), the apps SMMU, the
  `1500000`, `1740000`, `9680000` and `mc-virt` interconnects and the video
  clock controller; the camera clock controller (`ad00000`, driver
  `camcc-sc8180x` not built: `CONFIG_SC_CAMCC_8180X` is off) holds GCC,
  rpmhpd and the RPMh clocks; the GMU (`2c6a000.gmu`, never bound: the a6xx
  driver takes it over with `of_find_device_by_node()`) holds GCC, the GPU
  clock controller and the GPU SMMU. Until rpmhpd's `sync_state` runs,
  `rpmhpd_aggregate_corner()` clamps every rail to its highest corner in both
  the active and the sleep set ("Clamp to highest corner if sync_state
  hasn't happened"), so CX and MX can never collapse: the root cause of
  `aosd`/`cxsd`/`ddr` staying at 0. Test: `fw_devlink.sync_state=timeout
  deferred_probe_timeout=60` on the kernel command line forces every pending
  `sync_state` after 60 s.
- Result (28 Dec, kernel -39): "Timed out. Forcing sync_state()" for GCC,
  the GPU and video clock controllers, all four interconnects and rpmhpd,
  70 s after boot; audio still starts (the sound card is still deferred at
  the timeout but keeps retrying). The INT_MAX interconnect votes are gone,
  and the UFS GDSCs switched off. s2idle from 60%: 0.66 W (was 1.49 W from
  75%). Screen-off idle: 1.20 W. `aosd`/`cxsd`/`ddr` still 0. Left on:
  `pcie_0/1/3_gdsc`, because `gcc-sc8180x.c` marks every PCIe GDSC
  `ALWAYS_ON` (genpd then never powers them off); patch 0048 (-41) drops the
  flag from 0, 1 and 3. Also left: the clocks `clk_ignore_unused` keeps (UFS
  AXI/ICE/UniPro at 300 MHz, QSPI 150 MHz, SDCC2 100 MHz, QUP wrap1 SE4
  192 MHz, the PCIe 0/1/3 refgen and clkref clocks). And the NVMe's PCIe 2:
  `qcom_pcie_suspend_noirq()` keeps a controller with a link up powered in
  L0/L1 through s2idle by design (only its bus vote drops to 1 kB/s), so
  `pcie_2_gdsc` stays on under CX. The USB controllers' 1 GB/s votes are
  dropped in suspend (`dwc3_qcom_suspend()`).
- Kernel -42 (patch 0048) with the sync_state options: no power domain is
  on without a device any more (PCIe 0, 1, 3 and the UFS GDSCs are off).
  s2idle from 94%: 0.62 W; `aosd`/`cxsd`/`ddr` still 0. Left: the clocks
  `clk_ignore_unused` keeps, and the NVMe's PCIe 2 link. Next test: one boot
  without `clk_ignore_unused`.
- Without `clk_ignore_unused` (28 Dec, -42) the boot freezes about 1 s in:
  RCU stalls on one CPU, and the CPU-frequency threads wait on a lock held
  by `swapper/0:1` (the clock framework's prepare lock, held by
  `clk_disable_unused()`). With `trace_event=clk:clk_disable_complete
  tp_printk` the last clock switched off was `gcc_sdcc2_ahb_clk` (before it:
  gpu_cc_cxo, the UFS and PCIe 0/1/3 clkrefs, the UFS symbol clocks,
  `gcc_ufs_phy_ahb_clk`); in `clk_summary` order the next one is
  `gcc_qspi_cnoc_periph_ahb_clk`. Patch 0050 (-43) adds
  `clk_keep_unused=name,prefix*` to skip named clocks, to narrow it down
  one boot at a time.
- Keeping QSPI, display, CPR, boot ROM, the PCIe TBU, the serial engines,
  the NPU and even every PCIe clock still froze the boot (before the console
  drew anything). Windows' ACPI tables ([linux-surface/acpidumps](https://github.com/linux-surface/acpidumps),
  SQ1 and SQ2 alike) list in their PEP packages which clocks Windows turns on
  for each device: every PCIe controller, the NVMe's (`PCI2`) included,
  turns on `gcc_ufs_mem_clkref_en` and `gcc_ufs_card_clkref_en` and
  `gcc_aggre_noc_pcie_tbu_clk`, none of which the Linux device tree gives
  `pcie2`. The display (`GPU0`) turns on `disp_cc_mdss_rscc_ahb_clk`,
  `disp_cc_mdss_rscc_vsync_clk` and `disp_cc_mdss_edp_gtc_clk`; `IC10` (an
  I2C bus) the QUP wrap1 SE1 and SE4 clocks. No device lists the QSPI, CPR,
  boot ROM or NPU clocks: the firmware owns those. Every failed test switched
  the two "UFS" clkrefs off. (The NVMe turned out not to need them; see
  below.)
- Kernel -44 (patch 0051, `clk_unused_debug=<ms>`, with `quiet` kept so the
  console isn't seconds behind) showed the clocks the boot can't lose:
  `gcc_qspi*` (owned by the firmware; the -42 freeze) and
  `gcc_disp_hf_axi_clk`/`gcc_disp_sf_axi_clk` (the display's path to memory:
  the UEFI framebuffer is still being scanned out when disable-unused runs,
  msm is a module and claims them seconds later). With those kept the boot
  reaches Plasma with 36 clocks switched off (UFS, SD, PCIe 0/3, TBU, CPR,
  boot ROM, NPU, QUP wrap1 SE4) and the NVMe works, but msm fails with
  `disp_cc_mdss_edp_link_clk status stuck at 'off'`: the eDP PHY's reference
  is one of the five clkref gates (`ufs_card`, `ufs_mem`, `pcie_0/1/3`;
  not yet narrowed down). Keeping those too gives a working desktop with 19
  firmware clocks left instead of 52. dispcc is a module, so display clock
  controller clocks are never part of disable-unused.
- Measured effect: none. s2idle 0.61 W (was 0.62 W), screen-off idle 1.20 W
  (was 1.20 W), `aosd`/`cxsd` still 0. The clocks sit in power domains that
  are off anyway. The kit keeps `clk_ignore_unused`; the boot options stay
  in the kernel for later use. Remaining CX holder in s2idle: the NVMe's
  PCIe 2, which `qcom_pcie_suspend_noirq()` keeps powered with the link up;
  Windows' Modern Standby puts the link in L2 instead.
- The 60 Hz came from one tab: with the claude.ai tab in front, GPU
  interrupts stayed at 60/s; switching to another tab dropped them to
  10-15/s. A web page, not the kit. For power measurements, leave a static
  page in front or close the browser.

## Video core (hardware decoding): starting it through TrustZone

Research notes, Dec 2026. Nothing here is tested on our kernel yet.

- **Firmware.** linux-surface's firmware repository ships the Surface's
  video firmware twice: `qcom/msft/surface/pro-x-sq2/qcvss8180.mbn` and
  `qcom/venus-5.2/venus.mbn` are the same file (1,159,200 bytes, SHA-256
  `4e93d345…`). Googlebook OS pins exactly this file. (An earlier note here
  said the `venus-5.2` copy was SDM845's; that was wrong.)
- **The core.** SC8180X/SM8150 have Qualcomm's first Iris core ("Iris1",
  VPU 5). It speaks the HFI 4xx messages that upstream Venus already has for
  SDM845/SC7180, with a few register differences. Googlebook OS's Venus
  adaptation (`probe/video/venus-iris1.h`, based on Qualcomm's SM8150
  `msm-vidc` sources) lists them. Upstream Venus has a `VPU_VERSION_IRIS1`
  value but no platform that uses it.
- **Two ways to start it.** Upstream Venus starts the core either through
  TrustZone's Peripheral Authentication Service (PAS id 9:
  `qcom_mdt_load` → `qcom_scm_pas_auth_and_reset(9)` →
  `qcom_scm_mem_protect_video_var`) or, on a few chips, by writing the
  core's registers itself ("no-TZ"). Googlebook OS boots at EL2 and uses
  no-TZ, with register writes copied from Windows' `QcSkExt8180`. At EL1,
  Qualcomm's hypervisor doesn't let the kernel do that, so we need PAS 9.
- **Why PAS 9 should work at EL1.** We already start the audio DSP, the
  compute DSP and the modem through the same PAS service from EL1. Windows
  starts the video core through PAS too. Googlebook OS's own driver keeps a
  PAS 9 path. They found that `qcom_scm_pas_supported()` returns false on
  the Surface for every peripheral, including the running DSPs, so that
  check is no use here: only the real load/auth return values count.
- **Memory.** Windows reserves 0x500000 bytes for the video firmware with no
  fixed address. Googlebook OS uses 0x8c000000, inside the free gap
  (0x8bd80000 ++ 0x1a80000) in our device tree's memory map.
- **Resources** (from Googlebook OS): seven clocks (`axic`, `axi0`, `axi1`,
  `ahb`, `core` at 200 MHz, `vcodec`, `cvp`), three power domains (`venus`,
  `vcodec0`, `vcodec1`), four resets, three interconnect paths (`cpu-cfg`,
  `video-mem`, `firmware-mem`), firmware stream ID 0x2342, and
  content-protection ranges cp 0..0x25800000 and non-pixel
  0x1000000 ++ 0x24800000 (the same as SM8250's).

First test (kernel -25, patches 0032-0033): the device tree has the video
core node and the firmware region, and venus has SC8180X data with
`VPU_VERSION_IRIS1`, HFI 4xx and no `video-firmware` child (so TrustZone
starts it). The driver does nothing unless `venus-core` is loaded with
`sc8180x_experimental=1`, and then logs the firmware load error or the
TrustZone start result (`... TrustZone start returned N`). HFI start-up
after that may still fail on the Iris1 register differences; that's the
next step.

**Result on kernel -26 (Dec 18):** TrustZone started the core:
`firmware qcom/venus-5.2/venus.mbn at 0x8c000000 (5242880 bytes):
TrustZone start returned 0`. The firmware answered HFI core init and sent
its version (in a format venus doesn't parse). The driver then timed out
waiting for the core to report idle before power collapse
(`wait for cpu and video core idle fail (-110)`), and probe failed.
Qualcomm's SM8150 driver does three extra register writes on this core
(VPU5 ops: interrupt mask, DSP queue registers, CPU clock gating); kernel
-27 (patch 0034) adds them, and keeps the core powered rather than failing
if it still doesn't idle, so decoding can be tried.

**Kernel -27 (Dec 18):** the decoder registers (`/dev/video0`, `/dev/video1`;
H.264, VP8, VP9, HEVC, MPEG-2). Firmware version `14:VIDEO.IR.1.2-00042-PROD-1`.
The core still never reports idle (CPU status `0x0`, no WFI; control status
`0x1`, init only), and opening a decode session times out after 1 s (the
firmware doesn't answer session init). Qualcomm's SM8150 node powers all three
video power domains (MVSC, MVS0, and MVS1 for the CVP block) and all six
clocks whenever the core is on; we left MVS1 off. Kernel -28 (patch 0035)
powers it with the core.

**Kernel -29 dump (Dec 19):** after core init the firmware has consumed the
commands (command queue read 18 = write 18) and the driver has read all its
answers (message queue 814 = 814); 3 interrupts. Its debug messages are its
version and build date (Jul 30 2020); no failure reason. Opening a decode
session then times out: the command queue's write index grows (29, 40, ...
84) but its read index stays at 18, so the firmware never reads another
command, and its CPU never reaches WFI. Qualcomm's SM8150 driver powers the
codec (MVS0) and CVP (MVS1) domains with the core and hands them to
hardware-triggered mode when the firmware's low power mode is on; upstream's
4xx path powers MVS0 only per session. Kernel -30 (patch 0037) does it
Qualcomm's way, and makes low power mode a module option
(`venus_core.fw_low_power_mode`).

**Kernel -30 (Dec 19):** with the codec domains handed to the firmware, it
goes idle and accepts power collapse (the idle timeout is gone). After
power-on and TrustZone resume, though, it doesn't answer the restart
handshake (`failed to reset venus core`), and probe failed. Kernel -31
(patch 0038) keeps the core powered while the driver is loaded, like
Googlebook OS; `venus_core.iris1_power_collapse=1` tries power collapse.
While loaded, the driver blocks system sleep.

**Kernel -31 (Dec 19): hardware decoding works.** With the core kept powered,
`tools/video-test.sh` decoded 120 of 120 frames of a 1280x720 test clip in
0.62 s for VP8 and 0.63 s for H.264 (about 190 frames per second), through
GStreamer's `v4l2vp8dec` / `v4l2h264dec`. VP9 (`v4l2vp9dec`) produced no
frame and hit the script's 60 s timeout, with no kernel messages.
The decoded frames (frame 30 of each) are correct: full SMPTE colour bars,
right colours and layout, no tearing or offset.

**Kernel -32 (Dec 19):** without the AXI halt, the firmware still doesn't
answer the restart handshake after power collapse and TrustZone resume
(control status `0x0`), and reading the VBIF halt registers in the dump then
faulted. A fresh TrustZone start always works (probe), so kernel -33
(patch 0040) does what Googlebook OS does: with
`venus_core.iris1_power_collapse=1`, runtime suspend shuts the firmware down
when no video is open, and resume boots it again like probe.

**Kernel -33 (Dec 19):** the shutdown-and-reboot approach doesn't work
either: after `venus_shutdown()` and a fresh PAS start (`TrustZone start
returned 0` again), the firmware still doesn't answer the handshake (control
status `0x0`, queues untouched). Unloading and loading the module restarts
it every time. Differences between that and the in-driver restart: the
power domains are detached (`core_put`), the HFI queue memory is freed and
allocated again (`hfi_destroy`/`hfi_create`), and more time passes. Not yet
narrowed down. For now support 1.29 unloads the driver before sleep and
loads it again after resume; idle power with the core held on wasn't
measurably different (about 4.6 W either way; the comparison wasn't clean
because the module couldn't be unloaded at the time).

**Support 1.29 sleep test (Dec 19):** unloading the driver before sleep and
loading it after works for sleep, but the reload's probe failed with
`-ETIMEDOUT` in `core_power_v4()`, as did every later load until a reboot.
So "reloading restarts it" was only true for the first load after boot since
kernel -30: `venus_remove()` never powered the core off (runtime suspend
returns `-EBUSY` while it's kept on), so the codec GDSCs stayed in
hardware-triggered mode after the firmware was stopped and never switched on
again, and the clocks stayed on. Kernel -34 (patch 0041) powers the core off
on unbind, hands the domains back, and takes back domains left in hardware
mode at the next probe.

**Kernel -35 reload loop (Dec 26):** the first unload and load worked (VP8 and
H.264 decoded). The second load got past `core_power_v4()`, so 0041 fixed the
power domains, but the firmware didn't answer the boot handshake in
`venus_run()`. The dump that follows then deadlocked: `venus_run()` runs under
`hdev->lock` (from `venus_resume()`) and the dump's debug-queue read took the
same lock again, so `modprobe` hung uncancellable in D state and only a reboot
cleared it. Kernel -36 (patch 0044) reads the queue without the lock there, so
the next failure prints the firmware state instead of hanging. A second
firmware boot in one power-on still fails, the same as the in-driver restart. The -36 dump of the
failed boot: TrustZone start returned 0, but cpu status 0, ctrl status 0, and
every queue untouched (read and write 0) with no debug messages: the firmware
never ran at all, rather than starting and failing. Kernel -37 (0045) logs
what TrustZone's shutdown returns and the status registers after a working
boot.

**Kernel -37 results (Dec 26):** a working boot shows cpu status `0x1` and
ctrl status `0x40000001` (init done). TrustZone's shutdown returns 0, and the
next start returns 0 too, but the firmware never runs (both registers 0). The
same with `fw_low_power_mode=0`, so handing the codec domains to the firmware
isn't the cause. Googlebook OS for the Surface Pro X sees the same: its
TrustZone path keeps the core running and never asks for a second start ("Do
not repeat the known-failing second start"). Its 5-second idle shutdown and
restart work only because it boots Linux at EL2 (through Windows'
`tcblaunch.exe`) and starts the firmware directly instead of through
TrustZone: it maps the firmware through its own IOMMU stream (SID 0x2342)
and releases the CPU reset in the wrapper (`0xe3000` bit 4) itself, after
programming the firmware address range (`probe/video/sq2-venus-no-tz.h`).
At EL1, as this kit boots, the firmware boots once per power-on. System
sleep doesn't reset it either: with support 1.29 unloading the driver before
sleep, the load after resume failed the same way. So unloading around sleep
can't work; kernel -38 (patch 0046) instead leaves the Iris1 core powered
and idle through system sleep (runtime suspend's `-EBUSY` used to fail
sleep), to be tested with the support package's video sleep service masked.
With -38 the Surface slept with the driver loaded, but after resume every
session command timed out and the core's registers were at reset values
(ctrl status 0, interrupt mask `0x1f6` instead of the `0x1e2` the driver
writes): genpd switches a domain off at `suspend_noirq` once all its
devices count as suspended, whatever the driver does, and the domain devices
(venus, vcodec0/1, MMCX) have no driver. Kernel -39 (patch 0047) marks them
syscore while the core is meant to stay powered, so system sleep skips them
and the domains stay on.

**Kernel -39 works (Dec 26):** with the driver loaded and the video sleep
service masked, the Surface slept for 10 min 39 s (s2idle) and VP8 and H.264
decoded 120 of 120 frames before and after, with no timeouts. Battery drop
over that sleep: 0.62 Wh (about 3.5 W on average, with `energy_now` from
the SAM, which may update coarsely). The same sleep without the driver
loaded used 0.94 Wh in 12.1 min (about 4.7 W), so keeping the core powered
costs nothing measurable. Support 1.30 drops the video sleep service. Sleep
drawing 3.5-4.7 W at all means s2idle isn't reaching a low-power state;
that's a separate problem.


# Audio

Speaker playback is experimental; see the [Roadmap](../Roadmap.md) for what's
missing (starting the audio DSP at boot).

The patches in `kernel/patches/` add the audio hardware to the device tree, following the Lenovo Yoga C630, which has the same audio design:

- WCD9340 codec on SLIMbus
- two WSA881x speaker amplifiers
- APR/q6 on the ADSP

The SMMU stream IDs come from the Surface's own Windows IORT table. [Hardware findings](../development/Hardware-findings.md) records where every value comes from and every test result.

**What works:** the ADSP starts, SLIMbus comes up, the codec and both speaker amplifiers are detected, and the speakers play at normal volume.

**Microphones** (kernel-spx 6.18.3-25 and `surface-pro-x-support` 1.25 or later, not yet confirmed on the device): the two built-in digital microphones sit on the codec's DMIC0 and DMIC1 inputs and are both powered from MIC BIAS1; Googlebook OS for the Surface Pro X found that by powering one bias supply at a time. Kernel patch 0031 adds the bias routes, and the audio profile's "Mic" device routes DMIC0/DMIC1 through decimators DEC0/DEC1 and SLIMbus TX0/TX1 to MultiMedia2 (PCM device 1), at +12 dB (DEC volume 96).

**External displays:** audio over USB-C DisplayPort doesn't work yet: the audio DSP doesn't answer when asked to start its DisplayPort output, even with a display connected. Details on [USB-C and DisplayPort](../development/USB-C-and-DisplayPort.md).

**Speaker playback needs `surface-pro-x-support` 1.10 or later.** The codec wrongly reports a headphone plug (the Surface Pro X has no jack); with older profiles PipeWire switched to "headphones" and disconnected the speakers. 1.9 and later also make PipeWire play 16-bit: PipeWire would otherwise send 24-bit audio, which this DSP firmware plays about 48 dB too quietly (and crackly when turned up). The package includes a WirePlumber setting that makes PipeWire use 16-bit. Kernel-spx 6.18.3-9 also fixes the speakers' smart boost clock in the codec driver.

**What does not work yet:**

- **The ADSP does not start automatically yet.** Start it after each boot with `./tools/start-audio.sh`, or by hand:

```bash
echo on | sudo tee /sys/bus/platform/devices/qcom,slim-ngd*/power/control
for r in /sys/class/remoteproc/*; do [ "$(cat $r/name)" = adsp ] && echo start | sudo tee $r/state; done
sleep 10
echo on | sudo tee /sys/bus/platform/devices/wcd934x-soundwire*/power/control
for d in /sys/bus/soundwire/devices/sdw:*:0217:2110:*; do echo on | sudo tee $d/power/control; done
```

The `power/control` lines keep the SLIMbus controller, the SoundWire link and the speaker amplifiers out of runtime suspend. Without them, the amplifiers drop off the bus between streams. With `surface-pro-x-support` 1.7 or later installed, udev does this automatically, so only the `echo start` line is needed.

**Speakers popping rapidly.** Kernels before -21 ran the codec's headset detection on the headphone jack the Surface Pro X doesn't have. While the speakers were on, it reported play/pause button presses, so media players paused and resumed by themselves and the speakers popped each time. Kernel -21 turns headset detection off. If the popping still happens, run `./tools/audio-pop-capture.sh`: it saves the state of every audio layer in a few seconds and then stops the DSP, so the popping doesn't run on. Start audio again with `./tools/start-audio.sh`, and attach the `~/audio-pop-*.tar.gz` it made to an issue.

**Without speaker protection.** Windows protects the speakers with feedback-based speaker protection, and Linux doesn't have it here. Keep the volume moderate once the level problem is solved.

Kernel parameters for testing:

| Parameter | Effect |
|---|---|
| `snd_soc_sdm845.be_bits` | SLIMbus backend width, 16 (default) or 24 |
| `q6afe_dai.spx_slim_bits` | Forces the ADSP SLIMbus port width; 0 = auto |
| `snd_soc_wcd934x.spx_rx_bps` | Forces the codec's SLIMbus RX channel width; 0 = auto |

Only 16/16 works on this hardware. Every other combination stalls playback.

`kernel/debug-patches/` holds the step-by-step SLIMbus/BAM logging used during bring-up. It is not applied by default; copy a patch into `kernel/patches/` to use it.

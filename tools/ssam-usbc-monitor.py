#!/usr/bin/env python3
# Print the USB-C events the Surface Pro X's embedded controller (SAM) sends,
# for working out DisplayPort over USB-C. Plug and unplug a hub or display
# while it runs; Ctrl+C to stop.
#
# Run ON THE SURFACE:
#   sudo modprobe surface_aggregator_cdev
#   sudo ./ssam-usbc-monitor.py              # just listen
#   sudo ./ssam-usbc-monitor.py --ack        # also acknowledge each event
#
# Background: linux-surface/surface-pro-x issue #35. The Surface Pro X has no
# pmic_glink; USB-C events come from SAM target category 0x1b (USC), enabled
# through the standard SAM event registry. Without an acknowledgement the EC
# resends an event up to 5 times with the same sequence number. The field
# layout printed below is the issue's best guess, not confirmed.
import argparse
import ctypes
import datetime
import fcntl
import os
import struct
import sys

DEV = "/dev/surface/aggregator"
TC_USC = 0x1B


def _ioc(direction, nr, size):
    return (direction << 30) | (size << 16) | (0xA5 << 8) | nr


_W, _RW = 1, 3
REQUEST = _ioc(_RW, 1, 40)            # struct ssam_cdev_request
NOTIF_REGISTER = _ioc(_W, 2, 5)       # struct ssam_cdev_notifier_desc
NOTIF_UNREGISTER = _ioc(_W, 3, 5)
EVENT_ENABLE = _ioc(_W, 4, 7)         # struct ssam_cdev_event_desc
EVENT_DISABLE = _ioc(_W, 5, 7)


def event_desc(instance):
    # registry: SAM (tc 0x01, tid 0x01, enable 0x0b, disable 0x0c);
    # id: USC category and instance; flags: SSAM_EVENT_SEQUENCED.
    return struct.pack("<BBBBBBB", 0x01, 0x01, 0x0B, 0x0C, TC_USC, instance, 0x01)


def send_ack(fd, seq, port):
    """ACK as described in the issue: tc 0x1b, tid 0x01, iid 0x01, cid 0x03."""
    payload = ctypes.create_string_buffer(struct.pack("<III", seq, port, 0))
    req = bytearray(struct.pack("<BBBBHhQH6xQH6x",
                                TC_USC, 0x01, 0x03, 0x01,  # tc, tid, cid, iid
                                0, 0,                      # flags, status
                                ctypes.addressof(payload), len(payload.raw),
                                0, 0))
    fcntl.ioctl(fd, REQUEST, req, True)
    return struct.unpack_from("<h", req, 6)[0]


def decode(data):
    if len(data) != 11:
        return "(not 11 bytes, layout unknown)"
    seq, port, orient, etype, unk1, dp_prop, dp_conn, unk2 = struct.unpack("<IBBBBBBB", data)
    orient_s = {0: "normal", 1: "flipped", 2: "disconnect"}.get(orient, f"?{orient}")
    etype_s = {0: "disconnect", 1: "connect", 3: "DP change?"}.get(etype, f"?{etype}")
    return (f"seq={seq} port={port}({'top' if port == 1 else 'bottom' if port == 0 else '?'}) "
            f"orientation={orient_s} type={etype_s} unk1={unk1} "
            f"dp_link_prop={dp_prop} dp_link_conn={dp_conn} unk2={unk2}")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--instance", type=lambda s: int(s, 0), default=None,
                    help="event instance ID to enable (default: try 0, then 1)")
    ap.add_argument("--ack", action="store_true", help="acknowledge each event")
    args = ap.parse_args()

    if os.geteuid() != 0:
        sys.exit("run with sudo")
    if not os.path.exists(DEV):
        sys.exit(f"{DEV} missing: run 'sudo modprobe surface_aggregator_cdev' first")

    fd = os.open(DEV, os.O_RDWR)
    fcntl.ioctl(fd, NOTIF_REGISTER, struct.pack("<iB", 0, TC_USC))

    enabled = None
    for inst in ([args.instance] if args.instance is not None else [0, 1]):
        try:
            fcntl.ioctl(fd, EVENT_ENABLE, event_desc(inst))
            enabled = inst
            break
        except OSError as e:
            print(f"enabling USC events with instance {inst} failed: {e}")
    if enabled is None:
        fcntl.ioctl(fd, NOTIF_UNREGISTER, struct.pack("<iB", 0, TC_USC))
        sys.exit("could not enable USB-C events")

    print(f"Listening for USB-C events (instance {enabled}, ack {'on' if args.ack else 'off'}). "
          "Plug and unplug things; Ctrl+C to stop.", flush=True)
    buf = b""
    try:
        while True:
            buf += os.read(fd, 4096)
            while len(buf) >= 6:
                tc, tid, cid, iid, length = struct.unpack_from("<BBBBH", buf)
                if len(buf) < 6 + length:
                    break
                data, buf = buf[6:6 + length], buf[6 + length:]
                now = datetime.datetime.now().strftime("%H:%M:%S.%f")[:-3]
                print(f"{now} tc=0x{tc:02x} tid=0x{tid:02x} cid=0x{cid:02x} iid=0x{iid:02x} "
                      f"len={length} data={data.hex(' ')}")
                print(f"             {decode(data)}", flush=True)
                if args.ack and len(data) >= 5:
                    seq, port = struct.unpack_from("<IB", data)
                    try:
                        print(f"             ack -> status {send_ack(fd, seq, port)}", flush=True)
                    except OSError as e:
                        print(f"             ack failed: {e}", flush=True)
    except KeyboardInterrupt:
        pass
    finally:
        try:
            fcntl.ioctl(fd, EVENT_DISABLE, event_desc(enabled))
        except OSError as e:
            print(f"disabling events failed: {e}")
        fcntl.ioctl(fd, NOTIF_UNREGISTER, struct.pack("<iB", 0, TC_USC))
        os.close(fd)
        print("Stopped.")


if __name__ == "__main__":
    main()

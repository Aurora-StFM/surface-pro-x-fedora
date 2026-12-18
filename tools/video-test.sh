#!/bin/bash
# Test the video core's hardware decoder (venus, /dev/video*) with GStreamer.
#
# Makes short test clips with software encoders (VP8, VP9, and H.264 if an
# encoder is installed), decodes each through the hardware decoder
# (v4l2vp8dec, v4l2vp9dec, v4l2h264dec), and reports how many frames came
# out, how long it took, and saves the 30th decoded frame as a PNG so you can
# look at it. Kernel messages from the test are printed at the end.
#
# Load the driver first:
#   sudo modprobe venus_core sc8180x_experimental=1
#
# Usage: tools/video-test.sh            (send the report back)
#        tools/video-test.sh --install  (install the GStreamer packages first)
set -u

dir=/tmp/spx-video-test
frames=120
size="width=1280,height=720"

if [ "${1:-}" = "--install" ]; then
    sudo dnf install -y gstreamer1-plugins-good gstreamer1-plugins-bad-free \
        gstreamer1-plugin-openh264 || exit 1
fi

if ! ls /dev/video* >/dev/null 2>&1; then
    echo "No /dev/video devices: load the driver first:"
    echo "  sudo modprobe venus_core sc8180x_experimental=1"
    exit 1
fi
command -v gst-launch-1.0 >/dev/null || { echo "gst-launch-1.0 missing: run with --install"; exit 1; }

have() { gst-inspect-1.0 "$1" >/dev/null 2>&1; }

mkdir -p "$dir"
mark=$(date '+%Y-%m-%d %H:%M:%S')

echo "== hardware decoders GStreamer sees"
for e in v4l2h264dec v4l2h265dec v4l2vp8dec v4l2vp9dec v4l2mpeg2dec; do
    have "$e" && echo "   $e" || echo "   ($e: not found)"
done

# name, software encoder (+ caps), parser, hardware decoder
tests=(
    "vp8|vp8enc deadline=1 cpu-used=8|identity|v4l2vp8dec"
    "vp9|vp9enc deadline=1 cpu-used=8|vp9parse|v4l2vp9dec"
    "h264|openh264enc|h264parse|v4l2h264dec"
)

for t in "${tests[@]}"; do
    IFS='|' read -r name enc parse dec <<<"$t"
    echo
    echo "== $name"
    encoder=${enc%% *}
    if ! have "$encoder"; then echo "   skipped: no $encoder (try --install)"; continue; fi
    if ! have "$dec"; then echo "   skipped: no $dec"; continue; fi

    clip="$dir/$name.mkv"
    if ! gst-launch-1.0 -q videotestsrc pattern=smpte num-buffers=$frames ! "video/x-raw,$size,framerate=30/1" \
            ! videoconvert ! $enc ! $parse ! matroskamux ! filesink location="$clip" >/dev/null 2>&1; then
        echo "   could not make the test clip"; continue
    fi
    echo "   test clip: $frames frames, 1280x720, $(du -h "$clip" | cut -f1)"

    # Decode everything as fast as possible and count the frames that come out.
    start=$(date +%s.%N)
    out=$(timeout 60 gst-launch-1.0 -v filesrc location="$clip" ! matroskademux ! $parse ! $dec \
              ! fakesink silent=false sync=false 2>&1)
    status=$?
    end=$(date +%s.%N)
    got=$(grep -c 'chain' <<<"$out")
    secs=$(python3 -c "print('%.2f' % ($end - $start))")
    if [ "$status" -eq 0 ]; then
        echo "   decoded $got of $frames frames in $secs s"
    else
        echo "   decoder pipeline failed (exit $status) after $got frames; last messages:"
        grep -iE 'error|warn|fail' <<<"$out" | tail -5 | sed 's/^/     /'
    fi

    # Save frame 30 as a picture (identity ends the stream after 30 frames;
    # multifilesink keeps overwriting one file, so the last one is frame 30).
    png="$dir/$name-frame30.png"
    rm -f "$png"
    timeout 60 gst-launch-1.0 -q filesrc location="$clip" ! matroskademux ! $parse ! $dec \
        ! identity eos-after=30 ! videoconvert ! pngenc ! multifilesink location="$png" >/dev/null 2>&1
    if [ -s "$png" ]; then
        echo "   frame 30: $png (should show colour bars)"
    else
        echo "   no frame picture"
    fi
done

echo
echo "== kernel messages during the test"
journalctl -k --since "$mark" --no-pager -q | grep -iE 'venus|aa00000|video|smmu|iommu' | tail -30 | sed 's/^/   /'
echo "   (end)"

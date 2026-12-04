#!/bin/zsh
# Rebuilds every capture in presentation-assets/originals into ./out (raw, uncropped).
# Run from the repository root with an Apple Vision Pro simulator booted.
#
# The Simulator's head position can't be scripted, so viewpoints come from spinning and
# sliding the base (real app actions) plus the app's own photo renderer for exact cameras.
# Window placement in visionOS varies between launches (see README "Known limitations"):
# re-run a capture if a window lands clipped or in front of something.
set -e
HERE=${0:A:h}
CAP="$HERE/capture.sh"
OUT=${1:-./out}
DD=${DERIVED_DATA:-/tmp/storyboard3d-presentation-dd}

xcodebuild build -scheme Storyboard3DWorkspace \
  -destination 'platform=visionOS Simulator,name=Apple Vision Pro' \
  -derivedDataPath "$DD" -quiet
xcrun simctl install booted "$DD/Build/Products/Debug-xrsimulator/Storyboard3DWorkspace.app"

HERO=(-PCBackdrop hide -PCBaseOffset 0.72,0.53,0.1)

# Slide 2 and Slide 6: renders from the app's photo renderer, one frozen snapshot per shot.
for k in 0 1 2 3; do "$CAP" "$OUT" rend-shot$k -PCShot $k -PCRenders 1 $HERO -PCTimeline 0; done

# Runtime captures (Simulator screenshots, 3840 x 2160).
"$CAP" "$OUT" hero        -PCShot 1 $HERO -PCSpin 330 -PCTimeline 0
"$CAP" "$OUT" overview    -PCShot 1 $HERO -PCSpin 330                      # storyboard window open
"$CAP" "$OUT" projects    -PCStop projects
"$CAP" "$OUT" posestudio  -PCShot 1 -PCBackdrop hide -PCBaseOffset 0.35,0.45,0.15 -PCSpin 330 -PCTimeline 0 -PCSelect Leo -PCPoseStudio 1
"$CAP" "$OUT" locks       -PCShot 1 $HERO -PCSpin 330 -PCTimeline 0 -PCSceneLock 1 -PCSelect Leo
"$CAP" "$OUT" customize   -PCShot 1 $HERO -PCSpin 330 -PCTimeline 0 -PCCustomize 1
"$CAP" "$OUT" present     -PCShot 1 $HERO -PCSpin 330 -PCTimeline 0 -PCViewer 1 -PCSlideshow 1
# Viewfinder + the photo the real shutter takes from that same head position.
"$CAP" "$OUT" shutter     -PCShot 1 -PCBackdrop show -PCBaseOffset 0.72,0.60,0.15 -PCSpin 330 -PCTimeline 0 -PCPhoto 1 -PCShutter 1

DATA=$(xcrun simctl get_app_container booted pt.storyboard3d.Storyboard3DWorkspace data)
cp "$DATA/tmp/The Walk Home Slideshow.mp4" "$OUT/" 2>/dev/null || true
echo "Slideshow frames: ffmpeg -ss 1|3|5|7 -i \"$OUT/The Walk Home Slideshow.mp4\" -frames:v 1 frame.png"
echo "Leave Backdrop Image as you like it afterwards: the runs set it (Customize → Set, or Take Photo)."

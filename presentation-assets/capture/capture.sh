#!/bin/zsh
# Launches the Debug build in the booted visionOS Simulator with presentation-capture launch
# arguments, waits until the app says the scene is staged, then saves a Simulator screenshot.
# Any renders the run made (tmp/presentation-renders) are copied beside it.
#
# usage: capture.sh <out-dir> <name> [launch args...]
# e.g.   capture.sh ./out hero -PCShot 1 -PCBackdrop hide -PCBaseOffset 0.72,0.53,0.1 -PCSpin 330 -PCTimeline 0
set -e
BID=pt.storyboard3d.Storyboard3DWorkspace
OUTDIR=$1; NAME=$2; shift 2
mkdir -p "$OUTDIR"
xcrun simctl terminate booted $BID 2>/dev/null || true
sleep 1
DATA=$(xcrun simctl get_app_container booted $BID data)
rm -f "$DATA/tmp/presentation-ready.txt"; rm -rf "$DATA/tmp/presentation-renders"
xcrun simctl launch --console-pty booted $BID -PCEnabled 1 "$@" > "$OUTDIR/$NAME.log" 2>&1 &
for i in {1..240}; do [ -f "$DATA/tmp/presentation-ready.txt" ] && break; sleep 0.5; done
[ -f "$DATA/tmp/presentation-ready.txt" ] || { echo "timed out: $NAME"; exit 1; }
xcrun simctl io booted screenshot --display 1 "$OUTDIR/$NAME.png" >/dev/null 2>&1
[ -d "$DATA/tmp/presentation-renders" ] && { rm -rf "$OUTDIR/$NAME-renders"; cp -R "$DATA/tmp/presentation-renders" "$OUTDIR/$NAME-renders"; }
echo "saved $OUTDIR/$NAME.png"

#!/bin/zsh
# Launches the Debug app with the trailer performance, records the Simulator screen while it
# plays, and copies the beat log beside the movie.
# usage: record.sh <out-dir> [extra launch args...]
# The trailer take: record.sh take -PCShot 0 -PCBackdrop hide -PCBaseOffset 0.72,0.53,0.1 -PCTimelineReopen 1
set -e
BID=pt.storyboard3d.Storyboard3DWorkspace
OUT=$1; shift
mkdir -p "$OUT"
xcrun simctl terminate booted $BID 2>/dev/null || true
sleep 1
DATA=$(xcrun simctl get_app_container booted $BID data)
rm -f "$DATA/tmp/presentation-"{ready,go,done,beats}.txt
xcrun simctl launch --console-pty booted $BID -PCEnabled 1 -PCPerform trailer "$@" > "$OUT/app.log" 2>&1 &
for i in {1..240}; do [ -f "$DATA/tmp/presentation-ready.txt" ] && break; sleep 0.5; done
[ -f "$DATA/tmp/presentation-ready.txt" ] || { echo "timed out staging"; exit 1; }
rm -f "$OUT/raw.mov"
xcrun simctl io booted recordVideo --codec=h264 --display=1 --force "$OUT/raw.mov" > "$OUT/rec.log" 2>&1 &
REC=$!
sleep 2
echo go > "$DATA/tmp/presentation-go.txt"
for i in {1..240}; do [ -f "$DATA/tmp/presentation-done.txt" ] && break; sleep 0.5; done
sleep 1
kill -INT $REC
wait $REC 2>/dev/null || true
cp "$DATA/tmp/presentation-beats.txt" "$OUT/beats.txt"
echo "recorded $OUT/raw.mov"

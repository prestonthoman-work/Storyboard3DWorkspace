#!/usr/bin/env python3
"""Cuts the Storyboard 3D trailer from one continuous Simulator recording of the app.

usage: edit.py <raw.mov> <out.mp4>
Every picture comes from the recording; nothing is added: no text
overlays and no audio. It ends on the storyboard itself, playing the scene in the set.
"""
import math, subprocess, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

RAW, OUT = Path(sys.argv[1]), Path(sys.argv[2])
WORK = OUT.parent
W, H, FPS = 1920, 1080, 30

# (raw start, raw end, speed, crop x, y, w, h) in the 3840 x 2160 recording.
SEGMENTS = [
    (3.78, 8.78, 1.5, 480, 540, 2880, 1620),      # full turn of the set by its rim
    (9.78, 13.38, 1.3, 1450, 1000, 1600, 900),    # quick poses on Leo
    (20.59, 23.39, 1.0, 1360, 690, 1120, 630),    # the activity card: Add Shot, Panel 5 checks off
    (23.39, 27.09, 1.0, 720, 680, 2464, 1386),    # tap Ava, she waves, step 2 checks off
    (27.62, 35.62, 1.65, 480, 270, 2880, 1620),   # lift, camera, countdown, shutter
    (35.7, 37.4, 1.0, 1280, 650, 1280, 720),      # all three checked; What's next: Customize / Pose
    (39.39, 44.74, 1.5, 480, 360, 2880, 1620),    # storyboard comes up; scrub through it
    (45.75, 48.75, 1.2, 1015, 700, 1600, 900),    # write the new panel's line
    (48.67, 54.67, 1.0, 480, 360, 2880, 1620),    # play the storyboard: the set acts it out
]
END_CARD = 0

# --- Cut the footage ---------------------------------------------------------------------
parts = []
for i, (a, b, speed, x, y, w, h) in enumerate(SEGMENTS):
    parts.append(f"[0:v]trim=start={a}:end={b},setpts=(PTS-STARTPTS)/{speed},"
                 f"crop={w}:{h}:{x}:{y},scale={W}:{H}:flags=lanczos,fps={FPS},setsar=1[v{i}]")
graph = ";".join(parts) + ";" + "".join(f"[v{i}]" for i in range(len(SEGMENTS))) + \
    f"concat=n={len(SEGMENTS)}:v=1:a=0[out]"
base = WORK / "base.mp4"
subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(RAW), "-filter_complex", graph,
                "-map", "[out]", "-c:v", "libx264", "-crf", "12", "-preset", "fast", str(base)], check=True)
footage = sum((b - a) / s for a, b, s, *_ in SEGMENTS)
cuts = np.cumsum([0] + [(b - a) / s for a, b, s, *_ in SEGMENTS])
print("cuts at", [round(c, 2) for c in cuts])

# --- Text --------------------------------------------------------------------------------
FONT = "/System/Library/Fonts/SFNS.ttf"


def font(size, weight):
    f = ImageFont.truetype(FONT, size)
    try:
        f.set_variation_by_name(weight)
    except Exception:
        pass
    return f


def shadowed(layer):
    shadow = layer.split()[3].filter(ImageFilter.GaussianBlur(12)).point(lambda v: v * 0.6)
    out = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    out.putalpha(shadow)
    return Image.alpha_composite(out, layer)



def ease(t):
    return 0.5 - 0.5 * math.cos(math.pi * min(max(t, 0), 1))


# --- Compose: footage, fading out on the last frames ---------------------------
total = footage + END_CARD
total_frames = round(total * FPS)
reader = subprocess.Popen(["ffmpeg", "-loglevel", "error", "-i", str(base), "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                          stdout=subprocess.PIPE)
video = WORK / "video.mp4"
writer = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                           "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-preset", "slow",
                           "-crf", "16", "-pix_fmt", "yuv420p", str(video)], stdin=subprocess.PIPE)
n = 0
black = Image.new("RGB", (W, H), "black")
while True:
    raw = reader.stdout.read(W * H * 3)
    if len(raw) < W * H * 3:
        break
    t = n / FPS
    frame = Image.frombytes("RGB", (W, H), raw)
    if t < 0.35:
        frame = Image.blend(black, frame, t / 0.35)
    left = footage - t
    if left < 0.5:
        frame = Image.blend(black, frame, max(left / 0.5, 0))
    writer.stdin.write(frame.tobytes())
    n += 1
reader.wait()
writer.stdin.close()
writer.wait()
total = n / FPS

# --- Finish: silent, no audio track ---------------------------------------------------------
subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(video), "-c:v", "copy", "-an",
                "-movflags", "+faststart", str(OUT)], check=True)
print(f"wrote {OUT} ({total:.2f} s)")

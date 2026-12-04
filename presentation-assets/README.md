# Storyboard 3D: presentation image assets

Every image here comes from the actual app running in the visionOS Simulator (Xcode 27.2, Apple Vision Pro, visionOS 27.2). Nothing was drawn, mocked up or retouched, and no labels or arrows were added. All images use one scene, the app's built-in sample **The Walk Home**: a front yard with Leo (blue mannequin) and Ava (orange child figure), and four shots (1A–1D).

Quick review: `contact-sheet.png`.

## Folders

| Folder | Contents |
| --- | --- |
| `originals/` | Full-resolution PNGs, unmodified. Simulator screenshots are 3840 × 2160; app renders and photos are 2560 × 1440 (the app's native photo size). |
| `crops/` | Optional presentation crops cut from the originals. No scaling. |
| `exports/` | The app's real slideshow export (`the-walk-home-slideshow.mp4`, 1920 × 1080, 8 s) and one frame per shot taken from it. |
| `capture/` | Scripts that recreate everything (see "Recreating" below). |

## Two kinds of image (say which is which if asked)

- **Runtime capture**: a Simulator screenshot of the live app: the immersive set in the Simulator's sample living room, plus the real windows. These show the spatial experience.
- **App render**: the app's own photo renderer (`CompositionRenderer`, the same code that makes **Take Photo** photos and the demo's ready-made photos), aimed with fixed cameras in the set's space. These show the scene with no room or windows, at exact repeatable angles. All Slide 2 views come from one frozen snapshot of shot 1B, so the figures and props are identical and only the camera moves.

## Slide by slide

### Slide 1 · Storyboard 3D: "Plan your story in the space it happens."
- **Use:** `crops/slide-01-hero-crop-16x9.png` (runtime capture, 2720 × 1530): the set on its brass-rimmed base in a room, with the control panel behind it.
- Full frame: `originals/slide-01-hero.png`. This one has more room around the set for a title.
- Alternative (no room, no UI): `originals/slide-02-scene-three-quarter.png`.

### Slide 2 · "We experience stories in 3D. We usually plan them in 2D."
Same frozen moment (shot 1B, both characters waving), four cameras:
- `originals/slide-02-scene-front.png`: the flat "storyboard" view. Leo is half hidden behind the shrub, and the distance between the two characters can't be read.
- `originals/slide-02-scene-three-quarter.png`: both characters and both waves are clear.
- `originals/slide-02-scene-side.png`: shows how far apart they really stand, front to back.
- `originals/slide-02-scene-elevated.png`: the floor plan. It shows the spacing and how they face each other.
- Recommended layout: front alone, then side and elevated, to make the "what one flat picture hides" point. Use the three-quarter view if you only have room for three.

### Slide 3 · How creators plan scenes today
- **Recommendation: a text-led slide** (three columns: storyboards / physical models / desktop 3D). No new screenshot was made, and none of the app's images should stand in for the other tools.
- If you want one small image of this app beside the comparison, reuse `crops/slide-01-hero-crop-16x9.png`.

### Slide 4 · "The scene becomes something you can work around."
- **Spatial overview:** `originals/slide-04-spatial-overview.png` (runtime): the set in the room, the control panel on the left, and the storyboard window upper right with all four shots. The base's degree ring, the fixed cyan pointer and the brass move handle are visible.
- **Camera pair:**
  - `originals/slide-04-camera-viewfinder.png` (runtime): **Take Photo** open, with the viewfinder brackets framing the set against the sky backdrop.
  - `originals/slide-04-camera-photo.png`: the photo the app's real shutter took from exactly that head position. It is a genuine result of that framing; the viewfinder is narrower than the screenshot, so the photo is tighter.
- Suggested callouts (add in the deck, not in the files): "Spin the base by its rim" → the rim's degree marks and cyan pointer. "Slide it by the handle" → the brass handle. "Each shot is a moment in the set" → the storyboard window. "Frame it where you stand" → the viewfinder brackets.

### Slide 5 · "From an idea to a sequence of shots."
1. **Open:** `crops/slide-05-01-open-scene-crop.png` (full: `originals/slide-05-01-open-scene.png`). The projects screen with **The Walk Home** card.
2. **Stage:** `originals/slide-05-02-staging-pose-studio.png`. Leo is selected in the set (turn ring, tilt arc, toolbar), with the **Pose Studio** volume and its controls beside it.
3. **Keyframes:** `crops/slide-05-03-keyframe-timeline-crop.png`. The storyboard with a timeline and four keyframes (1A–1D, shot types and notes); 1B shows "Showing in set".
4. **Capture/result:** `exports/slide-05-04-slideshow-frame-1D.png` (or any of the four frames). These are real frames from the app's **slideshow export**, with its burned-in captions ("SHOT 1D · CU · 50 mm · 16:9 · Leo kneels to catch her."). Alternative: `crops/slide-05-04-present-crop.png`, the full-screen **Present** viewer in the room. The set sits in front of its lower edge and covers part of the caption, so the slideshow frame reads better.

### Slide 6 · "One scene. Two poses. A short visual sequence."
Same camera for every keyframe (app renders):
- First pose: `originals/slide-06-01-keyframe-1A.png`. Leo stands with arms crossed; Ava looks back.
- Second pose: `originals/slide-06-02-keyframe-1B.png`. Ava waves, and Leo waves back.
- Timeline: reuse `crops/slide-05-03-keyframe-timeline-crop.png`.
- Final camera capture: `originals/slide-06-04-final-photo-1D.png`. Shot 1D's photo: Leo kneels to catch Ava.
- Extra, if you want the full arc: `originals/slide-06-extra-keyframe-1C.png` (Ava runs, Leo reaches out) and `originals/slide-06-extra-keyframe-1D.png` (Leo crouches to catch her), from the same camera.

### Slide 7 · "Making the tools support the story."
All three exist in the current build:
1. Pose editing: `crops/slide-07-01-pose-studio-crop.png`. The Pose Studio figure on its turntable stage, with the joint buttons, Look At / Sit On / Lean On / Hold Hands, and Reset Whole Pose.
2. Timeline and keyframe selection: `crops/slide-05-03-keyframe-timeline-crop.png`.
3. Locks: `crops/slide-07-03-scene-lock-crop.png`. The **Scene locked / Unlock Scene** state, with Leo's toolbar showing his own lock.
- Extra: `originals/slide-07-extra-customize.png` shows the **Customize** panel (Set / Objects tabs, object library, characters).
- The planned simplification is not shown anywhere, because it isn't built. Present it as future direction.

### Slide 8 · "The hardest part: making powerful tools feel simple."
- **Recommendation:** reuse `originals/slide-01-hero.png` (full frame, set small in a calm room) beside the closing text. It echoes the opening without a new image. A text-only ending is the other good option; avoid adding a busy UI capture here.

## How these were produced

- A DEBUG-only driver, `Storyboard3DWorkspace/Debug/PresentationCapture.swift`, is attached by one line in `ContentView.swift`. It does nothing unless the app is launched with `-PCEnabled 1`, and it is compiled out of Release builds.
- It only triggers existing app actions: open the demo, accept the floating base, select a shot, choose the **Crouch** quick pose, spin the base, slide the base, open windows, Lock Scene, Customize, Take Photo, the shutter, Present, and the slideshow export.
- It uses its own project folder (`Library/Caches/PresentationCaptureProjects` in the app container), so your real projects were never opened or changed.
- The app preferences it touched (demo project ID, Backdrop Image setting) were restored from a backup afterwards.
- Screenshots are `xcrun simctl io booted screenshot`, at native resolution with no upscaling.

## Substitutions and limitations (honest notes)

- **Viewpoint.** This Mac has no Simulator GUI or input automation, so the simulated head position can't be moved. Runtime viewpoints were set with the app's own controls instead: spinning the base (turntable) and sliding the floating base into view. Exact "same scene, different camera" views come from the app's photo renderer.
- **No table.** The Simulator has no table detection, so the base floats. The Pose Studio panel says "Floating" for the same reason.
- **Shot 1D photo.** The demo normally leaves shot 1D for the viewer to pose and photograph. The driver did those steps for you: it applied the same **Crouch** quick pose the panel offers, then gave 1D a photo through the same render path the demo uses for 1A–1C's ready-made photos (a fixed camera, not the viewfinder). The only photo taken with the actual shutter is `slide-04-camera-photo.png`.
- **The demo's guide** (intro playback, pose-matching outline) was skipped by marking the demo finished. The guide works; it just isn't pictured.
- **Window placement varies.** visionOS places and restores windows differently from launch to launch, so several captures were taken more than once and the cleanest kept. The originals come from different runs with slightly different window layouts.
- **Present viewer.** The set overlaps the bottom of the Present window in the room view.
- **Present and storyboard windows** are seen at an angle, as visionOS places them, not flat.
- **Animatic export** exists in the app but wasn't captured; the slideshow export was used for Slide 5.

## Remaining manual steps

None are required. Optional extras that need a real Vision Pro:
- **On a real table:** the base and Pose Studio settle on a tabletop. The Simulator can't show this.
- **Mid-gesture:** someone pinching the rim, or posing a joint by hand. The Simulator can't show hands.

## Recreating

From the repo root, with the Apple Vision Pro simulator booted:

```sh
presentation-assets/capture/recreate-all.sh ./out
```

This builds the Debug app, installs it, and runs each capture. Run a single capture with `capture/capture.sh <out-dir> <name> <launch args>`. The launch arguments are listed at the top of `PresentationCapture.swift`; for example, `-PCViews` overrides the render cameras without rebuilding. Crops are plain pixel boxes taken from the originals:

| Crop | Source | Box (left, top, right, bottom) |
| --- | --- | --- |
| slide-01-hero-crop-16x9 | slide-01-hero | 480, 630, 3200, 2160 |
| slide-05-01-open-scene-crop | slide-05-01-open-scene | 1100, 500, 2740, 1420 |
| slide-05-03-keyframe-timeline-crop | slide-04-spatial-overview | 1650, 150, 3780, 1080 |
| slide-05-04-present-crop | slide-05-04-present-storyboard | 1100, 470, 3020, 1550 |
| slide-07-01-pose-studio-crop | slide-05-02-staging-pose-studio | 1450, 520, 3250, 1720 |
| slide-07-03-scene-lock-crop | slide-07-03-scene-lock | 1350, 680, 2650, 1700 |

`presentation-assets/` is about 100 MB of PNGs. It's untracked; add it to `.gitignore` or keep it outside the repo if you don't want it committed.

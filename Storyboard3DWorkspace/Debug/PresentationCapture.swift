//
//  PresentationCapture.swift
//  Storyboard3DWorkspace
//
//  DEBUG-only: stages the prepared demo for repeatable presentation screenshots in the
//  visionOS Simulator, which has no scriptable input. Nothing here runs unless the app is
//  launched with `-PCEnabled 1`, and none of it is compiled into Release builds.
//
//  It only calls the app's existing actions (open the demo, confirm the floating base, pick
//  a shot, spin the base, choose a quick pose, open windows, render a photo, export), using
//  a separate project folder so the real projects on the device are never read or changed.
//
//  Launch arguments (all optional, read through UserDefaults' argument domain):
//    -PCEnabled 1          turn the driver on
//    -PCShot n             select shot n (0-based) when staging is done
//    -PCSpin deg           spin the base (turntable) to this angle (use 0–360: "-30" reads as a flag)
//    -PCBaseOffset x,y,z   slide the floating base by this much (meters), as its move handle does
//    -PCTimeline 0         close the storyboard window
//    -PCSelect name        select an object or character by name
//    -PCPoseStudio 1       open the Pose Studio for the selected character
//    -PCPhoto 1            open Take Photo (the viewfinder)
//    -PCShutter 1          with -PCPhoto, press the shutter for the selected shot and save the photo it
//                          takes to tmp/presentation-renders/shutter.png
//    -PCCustomize 1        open Customize
//    -PCSceneLock 1        turn on Lock Scene
//    -PCScrub t            scrub the timeline to time t (seconds) after selecting
//    -PCRenders 1          render the views listed in `renderViews` to tmp/presentation-renders
//    -PCViews spec         replace those views: "name:ex,ey,ez:tx,ty,tz:mm;name2:..." (base space, meters)
//    -PCBackdrop hide|show set Backdrop Image to Hide Between Photos or Always Show
//    -PCStop projects      stop on the projects screen (after making the demo), without opening it
//    -PCViewer 1           open the full-screen storyboard viewer (Present)
//    -PCSlideshow 1        export the slideshow MP4 (to tmp, the app's normal export location)
//
//  When staging finishes it writes tmp/presentation-ready.txt, so a script knows when to
//  take the Simulator screenshot.
//

import SwiftUI

extension View {
    /// Stages a presentation screenshot when launched for one. A no-op otherwise, and in Release.
    @ViewBuilder
    func presentationCapture() -> some View {
        #if DEBUG
        modifier(PresentationCaptureDriver())
        #else
        self
        #endif
    }
}

#if DEBUG
import RealityKit
import UIKit

enum PresentationCapture {
    static var defaults: UserDefaults { .standard }
    static var isEnabled: Bool { defaults.bool(forKey: "PCEnabled") }

    static var tmp: URL { FileManager.default.temporaryDirectory }
    static var readyMarker: URL { tmp.appendingPathComponent("presentation-ready.txt") }
    static var rendersFolder: URL { tmp.appendingPathComponent("presentation-renders", isDirectory: true) }
    static var projectsFolder: URL {
        URL.cachesDirectory.appendingPathComponent("PresentationCaptureProjects", isDirectory: true)
    }

    /// Fixed cameras in the base's own space (meters; x right, y up, z toward the front),
    /// rendered from one snapshot of the shot, so only the viewpoint changes between them.
    static let renderViews: [(name: String, eye: SIMD3<Float>, target: SIMD3<Float>, lens: CaptureLens)] = [
        ("front", [-0.03, 0.055, 0.40], [-0.03, 0.035, 0.05], .standard),
        ("three-quarter", [-0.20, 0.10, 0.30], [-0.06, 0.035, 0.07], .standard),
        ("side", [0.38, 0.055, 0.08], [-0.02, 0.035, 0.065], .standard),
        ("elevated", [0.0, 0.30, 0.32], [-0.03, 0.0, 0.05], .standard),
        ("two-shot", [-0.20, 0.10, 0.30], [-0.065, 0.037, 0.07], .normal),
    ]

    /// The camera for the photo the driver gives shot 4 (the shot the demo leaves for the
    /// viewer), so the storyboard and slideshow are complete.
    static let shot4Angle = StarterScene.PhotoAngle(eye: [-0.07, 0.055, 0.30], target: [0.035, 0.028, 0.065], lens: .normal)

    static func log(_ message: String) {
        print("[PresentationCapture] \(message)")
    }
}

private struct PresentationCaptureDriver: ViewModifier {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var hasRun = false

    func body(content: Content) -> some View {
        content.task {
            guard PresentationCapture.isEnabled, !hasRun else { return }
            hasRun = true
            await run()
        }
    }

    private var defaults: UserDefaults { PresentationCapture.defaults }

    private func waitUntil(_ timeout: Double = 60, _ condition: () -> Bool) async {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !condition() && Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func run() async {
        try? FileManager.default.removeItem(at: PresentationCapture.readyMarker)
        // A separate project folder: the device's real projects are never touched.
        ProjectStore.storageOverride = PresentationCapture.projectsFolder
        try? FileManager.default.createDirectory(at: PresentationCapture.projectsFolder, withIntermediateDirectories: true)
        appModel.refreshProjects()
        await appModel.loadDefaultBackgroundIfNeeded()

        if defaults.string(forKey: "PCStop") == "projects" {
            // Make sure the demo exists, then show the projects screen it opens from.
            if appModel.demoProject == nil, await appModel.openDemo(fresh: true) { appModel.setDemoStage(.finished) }
            appModel.refreshProjects()
            try? await Task.sleep(for: .seconds(4))
            try? "ready".write(to: PresentationCapture.readyMarker, atomically: true, encoding: .utf8)
            return PresentationCapture.log("Ready (projects)")
        }

        // A fresh copy of The Walk Home each time, past its guided intro.
        guard await appModel.openDemo(fresh: true) else { return PresentationCapture.log("Couldn't open the demo") }
        appModel.setDemoStage(.finished)

        appModel.immersiveSpaceState = .inTransition
        switch await openImmersiveSpace(id: appModel.immersiveSpaceID) {
        case .opened: break
        default:
            appModel.immersiveSpaceState = .closed
            return PresentationCapture.log("Couldn't open the immersive space")
        }
        await waitUntil { appModel.immersiveSpaceState == .open && appModel.tablePlacement != .searching }
        // The Simulator has no tables: accept the floating base, as the guide's button does.
        appModel.confirmBase()
        try? await Task.sleep(for: .seconds(1))

        // The ready-made photos for shots 1–3.
        await appModel.prepareDemoPhotos()
        await waitUntil(90) { !appModel.isPreparingDemoPhotos }

        let keyframes = appModel.animator.timeline.keyframes
        // Shot 4: Leo kneels to catch Ava. The demo asks the viewer for this pose; choose the
        // same Crouch quick pose the panel offers, then photograph it like the others.
        if keyframes.count > 3, let leo = appModel.characters.first(where: { $0.name == "Leo" }) {
            appModel.selectKeyframe(keyframes[3])
            try? await Task.sleep(for: .milliseconds(400))
            appModel.selectObject(leo.id)
            appModel.applyPreset(.crouching)
            appModel.finishSceneEdit()
            appModel.selectObject(nil)
            try? await Task.sleep(for: .milliseconds(400))
            await photograph(keyframeIndex: 3, angle: PresentationCapture.shot4Angle)
        }

        if defaults.bool(forKey: "PCSlideshow") {
            await appModel.exportSlideshow()
            PresentationCapture.log("Slideshow: \(appModel.exports.exportedFile?.url.path ?? appModel.exports.exportError ?? "none")")
        }

        // The shot to show.
        let shot = defaults.string(forKey: "PCShot").flatMap { Int($0) } ?? 1
        let current = appModel.animator.timeline.keyframes
        if current.indices.contains(shot) { appModel.selectKeyframe(current[shot]) }
        if let time = defaults.string(forKey: "PCScrub").flatMap({ Double($0) }) {
            appModel.scrubTimeline(to: time, snapTolerance: 0)
        }
        try? await Task.sleep(for: .milliseconds(600))

        if defaults.bool(forKey: "PCRenders") { await renderViews() }

        if let offset = defaults.string(forKey: "PCBaseOffset") {
            let parts = offset.split(separator: ",").compactMap { Float($0) }
            if parts.count == 3 {
                let base = appModel.workspace.baseAnchor
                base.setPosition(base.position(relativeTo: nil) + SIMD3(parts[0], parts[1], parts[2]), relativeTo: nil)
            }
        }
        if let degrees = defaults.string(forKey: "PCSpin").flatMap({ Double($0) }) {
            // One small pinch-drag on the rim, as a person's first spin (it retires the
            // spin hint the same way), then the exact angle.
            let base = appModel.workspace.baseAnchor.position(relativeTo: nil)
            let radius = appModel.workspace.baseRadius
            appModel.dragTurntable(to: base + SIMD3(radius, 0, 0))
            appModel.dragTurntable(to: base + SIMD3(radius, 0, -0.01))
            appModel.endTurntableDrag()
            try? await Task.sleep(for: .milliseconds(300))
            appModel.workspace.setBaseSpin(Float(degrees) * .pi / 180)
        }


        switch defaults.string(forKey: "PCBackdrop") {
        case "hide": appModel.backdropVisibilityPreference = .hideBetweenPhotos
        case "show": appModel.backdropVisibilityPreference = .alwaysShow
        default: break
        }

        if defaults.bool(forKey: "PCSceneLock") { appModel.setSceneLocked(true) }
        if let name = defaults.string(forKey: "PCSelect"), let object = appModel.objects.first(where: { $0.name == name }) {
            appModel.selectObject(object.id)
        }
        if defaults.bool(forKey: "PCCustomize") { appModel.isCustomizing = true }
        if defaults.bool(forKey: "PCPhoto") { appModel.beginTakingPhoto() }
        if defaults.bool(forKey: "PCShutter"), let keyframe = appModel.animator.selectedKeyframe {
            try? await Task.sleep(for: .seconds(2))
            let before = appModel.photos.primaryPhoto(for: keyframe.id)?.id
            appModel.takePhotoForSelectedKeyframe()
            await waitUntil(60) { appModel.photos.primaryPhoto(for: keyframe.id)?.id != before }
            if let photo = appModel.photos.primaryPhoto(for: keyframe.id), photo.id != before,
               let data = appModel.photos.image(for: photo)?.pngData() {
                try? FileManager.default.createDirectory(at: PresentationCapture.rendersFolder, withIntermediateDirectories: true)
                try? data.write(to: PresentationCapture.rendersFolder.appendingPathComponent("shutter.png"))
                PresentationCapture.log("Shutter photo saved")
            } else {
                PresentationCapture.log("Shutter: no new photo (\(String(describing: appModel.capture.status)))")
            }
        }
        if defaults.string(forKey: "PCTimeline") == "0" {
            // Wait for the panel to have opened it first.
            await waitUntil(10) { appModel.isTimelineWindowOpen }
            try? await Task.sleep(for: .seconds(1))
            PresentationCapture.log("Storyboard window open: \(appModel.isTimelineWindowOpen); closing it")
            dismissWindow(id: TimelineWindow.windowID)
            try? await Task.sleep(for: .seconds(1))
            PresentationCapture.log("Storyboard window open after closing: \(appModel.isTimelineWindowOpen)")
        }
        // visionOS restores windows from the last launch; close any this capture didn't ask for.
        if !defaults.bool(forKey: "PCViewer") { dismissWindow(id: StoryboardViewer.windowID) }
        if !defaults.bool(forKey: "PCPoseStudio") { dismissWindow(id: PoseStudioView.windowID) }
        if defaults.bool(forKey: "PCViewer") {
            openWindow(id: StoryboardViewer.windowID)
        }
        if defaults.bool(forKey: "PCPoseStudio") {
            openWindow(id: PoseStudioView.windowID)
        }

        PresentationCapture.log("Base at \(appModel.workspace.baseAnchor.position(relativeTo: nil)), radius \(appModel.workspace.baseRadius)")
        try? await Task.sleep(for: .seconds(3))
        try? "ready".write(to: PresentationCapture.readyMarker, atomically: true, encoding: .utf8)
        PresentationCapture.log("Ready")
    }

    /// Gives a shot a photo the way the demo gives shots 1–3 theirs: the app's photo renderer,
    /// from a fixed camera in the base's space, at the shot's poses.
    private func photograph(keyframeIndex: Int, angle: StarterScene.PhotoAngle) async {
        let timeline = appModel.animator.timeline
        guard timeline.keyframes.indices.contains(keyframeIndex), let background = appModel.background else { return }
        let keyframe = timeline.keyframes[keyframeIndex]
        guard appModel.photos.primaryPhoto(for: keyframe.id) == nil else { return }
        let workspace = appModel.workspace
        let snapshot = workspace.snapshot(at: keyframe.poses, characterPoses: keyframe.characterPoses,
                                          keyframedObjects: timeline.keyframedObjectIDs,
                                          holds: timeline.heldProps(at: keyframe.time))
        let camera = workspace.baseCamera(eye: angle.eye, target: angle.target, lens: angle.lens)
        do {
            let image = try await CompositionRenderer().render(
                snapshot: snapshot, backdrop: workspace.backdrop, backdropPose: nil, background: background.image,
                camera: camera, lighting: appModel.captureLighting, look: appModel.captureLook)
            if let photo = appModel.photos.add(image, lens: angle.lens, keyframe: keyframe.id, camera: camera,
                                               lighting: appModel.captureLighting, look: appModel.captureLook) {
                appModel.photos.setPrimary(photo)
                appModel.exports.invalidate()
                appModel.documentChanged()
            }
        } catch {
            PresentationCapture.log("Shot \(keyframeIndex + 1) photo failed: \(error.localizedDescription)")
        }
    }

    /// Renders the selected shot from each fixed camera with the app's photo renderer. The
    /// scene is snapshotted once, so every view shows exactly the same poses.
    private func renderViews() async {
        let folder = PresentationCapture.rendersFolder
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let background = appModel.background,
              let keyframe = appModel.animator.timeline.keyframe(appModel.animator.selectedKeyframeID ?? UUID()) else {
            return PresentationCapture.log("Nothing to render")
        }
        let timeline = appModel.animator.timeline
        let workspace = appModel.workspace
        let snapshot = workspace.snapshot(at: keyframe.poses, characterPoses: keyframe.characterPoses,
                                          keyframedObjects: timeline.keyframedObjectIDs,
                                          holds: timeline.heldProps(at: keyframe.time))
        var views = PresentationCapture.renderViews
        if let spec = defaults.string(forKey: "PCViews") {
            views = spec.split(separator: ";").compactMap { entry in
                let fields = entry.split(separator: ":")
                guard fields.count == 4 else { return nil }
                let eye = fields[1].split(separator: ",").compactMap { Float($0) }
                let target = fields[2].split(separator: ",").compactMap { Float($0) }
                guard eye.count == 3, target.count == 3, let mm = Int(fields[3]) else { return nil }
                return (String(fields[0]), SIMD3(eye[0], eye[1], eye[2]), SIMD3(target[0], target[1], target[2]), CaptureLens(mm))
            }
        }
        for view in views {
            let camera = workspace.baseCamera(eye: view.eye, target: view.target, lens: view.lens)
            do {
                let image = try await CompositionRenderer().render(
                    snapshot: snapshot, backdrop: workspace.backdrop, backdropPose: nil, background: background.image,
                    camera: camera, lighting: appModel.captureLighting, look: appModel.captureLook)
                if let data = UIImage(cgImage: image).pngData() {
                    try data.write(to: folder.appendingPathComponent("\(view.name).png"))
                }
            } catch {
                PresentationCapture.log("Render \(view.name) failed: \(error.localizedDescription)")
            }
        }
    }
}
#endif

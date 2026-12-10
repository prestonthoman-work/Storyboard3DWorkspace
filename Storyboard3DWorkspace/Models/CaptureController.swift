//
//  CaptureController.swift
//  Storyboard3DWorkspace
//

import CoreGraphics
import Foundation
import RealityKit
import UIKit

/// The capture camera: its settings (lens, frame and lens blur, lighting), the self-timer,
/// what the last capture did, and rendering photos of the scene.
///
/// `AppModel` owns one. It decides which keyframe a photo belongs to and wraps each capture in
/// undo and saving, so this type never reaches back into the project, the photo library, or
/// the undo history: it renders and reports, and `AppModel` files the result.
@MainActor
@Observable
final class CaptureController {
    enum Status: Hashable {
        case attached(keyframeNumber: Int)
        case libraryOnly
        case retaken(keyframeNumber: Int)
        case saved
        case failed(String)
    }

    private let workspace: WorkspaceScene

    init(workspace: WorkspaceScene) {
        self.workspace = workspace
    }

    // MARK: Settings

    /// The lens and frame shape follow the shot camera (`AppModel` keeps them in step).
    var lens: CaptureLens = .standard

    /// Frame shape, lens blur, and film grade for new captures.
    var look: CaptureLook = .standard

    var lighting: LightingPreset = .studio {
        didSet { if lighting != oldValue { refreshLightingPreview() } }
    }

    /// Light the diorama in the headset with the capture lighting, instead of the room's.
    /// Remembered across launches.
    var isLightingPreviewOn: Bool = UserDefaults.standard.bool(forKey: "isLightingPreviewOn") {
        didSet {
            UserDefaults.standard.set(isLightingPreviewOn, forKey: "isLightingPreviewOn")
            refreshLightingPreview()
        }
    }

    /// Whether the scene is showing in the room. The lighting preview only applies there.
    var isSpaceOpen = false {
        didSet { if isSpaceOpen != oldValue { refreshLightingPreview() } }
    }

    /// Where photos are taken from: the shot camera, in the room. The lighting preview aims its
    /// lights from here so the set in the headset is lit the way the photo will be.
    @ObservationIgnored var shotCamera: (() -> CaptureCamera)?

    /// Applies (or removes) the in-headset lighting preview to match the settings.
    func refreshLightingPreview() {
        let preset = isLightingPreviewOn && isSpaceOpen ? lighting : nil
        let camera = shotCamera?() ?? viewerCamera()
        Task { await workspace.setLightingPreview(preset, camera: camera) }
    }

    /// A camera where the viewer is standing, looking where they look. Used once by Use My
    /// View to place the shot camera; photos never follow the viewer's head.
    func viewerCamera() -> CaptureCamera {
        if let head = SpatialTrackingService.shared.viewerTransform {
            return .level(fromHead: head, lens: lens)
        }
        // No head tracking (such as in Simulator): look at the base from a standing position.
        return .looking(from: SpatialTrackingService.fallbackViewerPosition,
                        at: workspace.baseAnchor.position(relativeTo: nil), lens: lens)
    }

    // MARK: Status

    /// True from the moment the shutter fires until the photo is rendered.
    var isCapturing: Bool { isShutterFiring || isRendering }
    /// The self-timer has ended and the shot is being set up, before rendering starts.
    private var isShutterFiring = false
    private(set) var isRendering = false
    private(set) var isSavingToPhotos = false
    private(set) var isRenderingPreview = false
    /// What the last capture did, shown under the shutter.
    var status: Status?
    /// Seconds left on the self-timer, or nil when no countdown is running.
    private(set) var countdown: Int?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?

    var isBusy: Bool { isCapturing || countdown != nil }

    // MARK: Self-timer

    /// Counts down (`seconds`, 3, 2, 1) then runs `shutter`. With 0 seconds it fires right
    /// away: the shot camera holds still on its own, so nobody needs to look back at the set.
    func startCountdown(seconds: Int = 0, then shutter: @escaping @MainActor () async -> Void) {
        guard !isBusy else { return }
        status = nil
        // With no timer the shutter is firing from this moment, so a second press can't start
        // another photo before this one's task begins.
        if seconds <= 0 { isShutterFiring = true }
        countdownTask = Task { [weak self] in
            for remaining in stride(from: seconds, through: 1, by: -1) {
                self?.countdown = remaining
                self?.workspace.playInterfaceSound(.tick, gain: -12)
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            // Swap the "1" for the developing spinner and give the interface a frame to show
            // it before the render starts.
            self?.isShutterFiring = true
            self?.countdown = nil
            try? await Task.sleep(for: .milliseconds(50))
            // Cancelled in that frame (Done, Customize, a demo step): no photo after all. With no
            // timer the loop above never runs, so this is the only cancellation check.
            if Task.isCancelled {
                self?.isShutterFiring = false
                return
            }
            await shutter()
            self?.isShutterFiring = false
        }
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
    }

    // MARK: Rendering

    /// A photo just rendered, with everything needed to file it and render it again.
    struct Shot {
        let image: CGImage
        let camera: CaptureCamera
        let lens: CaptureLens
        let lighting: LightingPreset
        let look: CaptureLook
    }

    /// Photographs the scene as it is now, from the shot camera (`camera`, in the room), with
    /// the current lighting and look: a flash and shutter sound, then the render. The backdrop
    /// goes straight behind the set as the camera sees it, exactly as in the live preview.
    /// The scene is copied before anything else happens, so the photo is exactly the moment
    /// the shutter fired.
    func shoot(from camera: CaptureCamera, backdrop: CompositionRenderer.Backdrop) async throws -> Shot {
        isRendering = true
        defer { isRendering = false }
        let snapshot = CompositionRenderer.snapshot(of: workspace.baseAnchor)
        let lighting = lighting, look = look
        workspace.shotCameraRig.flashShutter()
        workspace.playInterfaceSound(.shutter, gain: -4)
        let image = try await CompositionRenderer().render(snapshot: snapshot, backdrop: backdrop, camera: camera,
                                                           lighting: lighting, look: look)
        return Shot(image: image, camera: camera, lens: camera.lens, lighting: lighting, look: look)
    }

    /// Re-shoots a saved angle of a posed scene (from `WorkspaceScene.snapshot(at:)`) with the
    /// current lens, lighting, and look.
    /// - Parameters:
    ///   - backdrop: The backdrop (with its old room pose, for a photo taken from the viewer's head).
    ///   - look: Overrides the current look (a shot-camera photo keeps its shot's frame shape).
    ///   - keepsLens: Use the camera's own lens rather than the current one.
    func retake(_ snapshot: Entity, from camera: CaptureCamera, backdrop: CompositionRenderer.Backdrop,
                look: CaptureLook? = nil, keepsLens: Bool = false) async throws -> (image: CGImage, camera: CaptureCamera) {
        isRendering = true
        defer { isRendering = false }
        var camera = camera
        if !keepsLens { camera.lens = lens }
        let image = try await CompositionRenderer().render(snapshot: snapshot, backdrop: backdrop, camera: camera,
                                                           lighting: lighting, look: look ?? self.look)
        return (image, camera)
    }

    /// A small full-quality render from the shot camera (including lens blur, which the live
    /// preview leaves out). Nil if it can't render.
    func renderPreview(from camera: CaptureCamera, backdrop: CompositionRenderer.Backdrop) async -> UIImage? {
        guard !isRenderingPreview else { return nil }
        isRenderingPreview = true
        defer { isRenderingPreview = false }
        let image = try? await CompositionRenderer().render(
            snapshot: CompositionRenderer.snapshot(of: workspace.baseAnchor), backdrop: backdrop,
            camera: camera, lighting: lighting, look: look,
            width: CompositionRenderer.previewWidth, height: CompositionRenderer.previewHeight)
        return image.map(UIImage.init(cgImage:))
    }

    /// Saves an image to the person's Photos library, reporting the result in `status`.
    func saveToPhotos(_ image: UIImage) async {
        guard !isSavingToPhotos else { return }
        isSavingToPhotos = true
        defer { isSavingToPhotos = false }
        do {
            try await PhotoLibrarySaver.save(image)
            status = .saved
        } catch {
            status = .failed(error.localizedDescription)
        }
    }
}

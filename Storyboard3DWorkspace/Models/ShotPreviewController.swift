//
//  ShotPreviewController.swift
//  Storyboard3DWorkspace
//

import CoreGraphics
import Foundation
import RealityKit
import UIKit

/// The live shot preview: what the shot camera sees, redrawn as soon as anything in it
/// changes, so moving the camera, a character, or the backdrop shows up right away.
///
/// It renders the app's own scene offscreen with one long-lived renderer (the same backdrop
/// placement, lighting, and film finish a photo uses), from the shot camera, never from the
/// viewer's head. Looking around in the headset doesn't change it. Lens blur is left out to
/// keep it quick; photos include it.
///
/// How it stays immediate:
/// - It watches a cheap fingerprint of everything that shows (`Key`) many times a second and
///   draws only when it changes, so it costs nothing while the shot holds still.
/// - It draws one frame at a time. When a frame finishes and things have moved on, the next
///   one is drawn from the newest state right away; there's never a queue of stale frames,
///   and an older frame can never replace a newer one.
/// - The renderer is made once. A new backdrop, lighting, or look changes it in place; only
///   a new picture size (a much narrower frame shape) builds another.
@MainActor
@Observable
final class ShotPreviewController {
    /// What to draw: everything a photo would use.
    struct Frame {
        let snapshot: Entity
        let camera: CaptureCamera
        let lighting: LightingPreset
        let look: CaptureLook
        let backdrop: CompositionRenderer.Backdrop
    }

    /// Everything that changes the picture, cheap to read: when it's the same as for the last
    /// frame drawn, there's nothing new to draw.
    struct Key: Equatable {
        /// The set: every entity's pose and visibility, where the base stands, and the
        /// project's edit count (for changes that aren't poses, such as colors).
        var scene: Int
        var camera: ShotCamera
        var lighting: LightingPreset
        var look: CaptureLook
        var backdropImage: ObjectIdentifier
        var framing: BackdropFraming
    }

    /// How often it looks for changes while nothing is drawing.
    static let pollInterval: Duration = .milliseconds(16)

    /// The latest frame: only the picture inside the frame shape's bars.
    private(set) var image: UIImage?
    /// The frame shape `image` was cut to.
    private(set) var imageFormat: FrameFormat = .widescreen
    /// The renderer couldn't start (no Metal device, or it threw).
    private(set) var failed = false
    /// Frames drawn since starting, and how long the last took, for tuning on the headset.
    private(set) var framesDrawn = 0
    private(set) var lastFrameDuration: Duration?
    var isRunning: Bool { task != nil }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var renderer: CompositionRenderer.Sequence?
    @ObservationIgnored private var lastKey: Key?
    /// Bumped by `start` and `stop`. A draw still awaiting the renderer when it changes throws its
    /// result away, so a stopped preview never gets its set copy back, and an old run's frame
    /// never lands in a new one.
    @ObservationIgnored private var generation = 0

    /// Starts drawing.
    /// - Parameters:
    ///   - key: The current fingerprint; nil skips this turn (such as while a photo renders).
    ///   - frame: Asked for only when the fingerprint changed; nil skips this turn.
    func start(key: @escaping @MainActor () -> Key?, frame: @escaping @MainActor () -> Frame?) {
        guard task == nil else { return }
        generation += 1
        failed = false
        lastKey = nil
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let current = key(), current != self.lastKey, let next = frame() {
                    self.lastKey = current
                    await self.draw(next)
                    // Straight on to the next check: if things moved while this frame drew,
                    // the newest state is drawn now.
                    await Task.yield()
                    continue
                }
                try? await Task.sleep(for: Self.pollInterval)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        generation += 1
        lastKey = nil
        // The renderer holds a copy of the set; let it go while nothing's composing.
        renderer = nil
    }

    /// Draw again on the next check even if nothing seems to have changed.
    func invalidate() {
        lastKey = nil
    }

    /// The render size for a frame shape: 16:9 (photos always render 16:9 and are cut to
    /// shape), larger for narrow shapes so the picture inside the bars keeps enough detail.
    static func renderSize(for format: FrameFormat) -> (width: Int, height: Int) {
        format.pillarFraction > 0.1 ? (1024, 576) : (768, 432)
    }

    /// Draws one frame right away (also used by tests).
    func draw(_ frame: Frame) async {
        let run = generation
        let started = ContinuousClock.now
        var look = frame.look
        look.depthOfField = nil
        let format = look.format
        let size = Self.renderSize(for: format)
        do {
            if renderer == nil || renderer?.width != size.width || renderer?.height != size.height {
                renderer = nil
                let made = try await CompositionRenderer.Sequence(
                    backdrop: frame.backdrop, lighting: frame.lighting, look: look,
                    width: size.width, height: size.height)
                guard run == generation else { return }
                renderer = made
            }
            guard let renderer else { return }
            try await renderer.setLighting(frame.lighting)
            renderer.look = look
            let rendered = try await renderer.render(
                snapshot: frame.snapshot,
                frame: CameraPath.Frame(camera: frame.camera, verticalFOV: frame.camera.lens.verticalFOV),
                backdrop: frame.backdrop)
            guard run == generation else { return }
            let picture = rendered.cropping(to: format.pictureRect(width: rendered.width, height: rendered.height)) ?? rendered
            image = UIImage(cgImage: picture)
            imageFormat = format
            failed = false
            framesDrawn += 1
            lastFrameDuration = ContinuousClock.now - started
        } catch {
            guard run == generation else { return }
            failed = true
        }
    }

    // MARK: Fingerprint

    /// A hash of every entity's pose and visibility under `root`, and `root`'s place in the
    /// room. Walking the set is far cheaper than copying and drawing it, so this can run every
    /// few milliseconds.
    static func sceneFingerprint(of root: Entity, revision: Int) -> Int {
        var hasher = Hasher()
        hasher.combine(revision)
        let world = root.transformMatrix(relativeTo: nil)
        hasher.combine(world.columns.0)
        hasher.combine(world.columns.1)
        hasher.combine(world.columns.2)
        hasher.combine(world.columns.3)
        func visit(_ entity: Entity) {
            hasher.combine(entity.isEnabled)
            guard entity.isEnabled else { return }
            let transform = entity.transform
            hasher.combine(transform.translation)
            hasher.combine(transform.rotation.vector)
            hasher.combine(transform.scale)
            if let model = entity as? ModelEntity, !model.jointTransforms.isEmpty {
                for joint in model.jointTransforms {
                    hasher.combine(joint.translation)
                    hasher.combine(joint.rotation.vector)
                }
            }
            for child in entity.children { visit(child) }
        }
        visit(root)
        return hasher.finalize()
    }
}

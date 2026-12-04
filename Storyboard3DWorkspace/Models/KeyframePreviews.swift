//
//  KeyframePreviews.swift
//  Storyboard3DWorkspace
//

import CoreGraphics
import RealityKit
import UIKit

/// A small picture of every shot, rendered from a fixed three-quarter view of the set, so the
/// storyboard shows what each moment looks like before anyone has photographed it. A shot's
/// own photo always takes its place once there is one.
///
/// Previews are only re-rendered when what a shot shows changes: its poses, the objects'
/// looks, or the base. Retiming a shot or editing its notes doesn't re-render it.
@MainActor
@Observable
final class KeyframePreviews {
    /// The latest preview of each shot.
    private(set) var images: [Keyframe.ID: UIImage] = [:]

    /// Everything a preview depends on. When it's unchanged, the preview is current.
    struct Signature: Equatable {
        var keyframe: ProjectState.KeyframeState
        var appearance: [ModelRecipe]
        var base: ModelRecipe
        var baseDiameter: Double
    }

    @ObservationIgnored private var rendered: [Keyframe.ID: Signature] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Small enough to render quickly; the storyboard shows them at thumbnail size.
    static let size = (width: 480, height: 270)

    func image(for id: Keyframe.ID) -> UIImage? { images[id] }

    /// Forgets every preview (another project was opened).
    func reset() {
        task?.cancel()
        task = nil
        images = [:]
        rendered = [:]
    }

    /// Renders the shots whose previews are out of date, one at a time, in the background.
    /// A newer request replaces one in progress.
    func refresh(timeline: KeyframeTimeline, workspace: WorkspaceScene,
                 background: CGImage, appearance: [ModelRecipe], base: ModelRecipe, baseDiameter: Double,
                 isBusy: @escaping () -> Bool) {
        task?.cancel()
        let ids = Set(timeline.keyframes.map(\.id))
        images = images.filter { ids.contains($0.key) }
        rendered = rendered.filter { ids.contains($0.key) }

        task = Task { [weak self] in
            for keyframe in timeline.keyframes {
                guard let self, !Task.isCancelled else { return }
                var state = ProjectState.KeyframeState(keyframe)
                // Only what the picture shows.
                state.time = 0
                state.note = nil
                state.shotType = nil
                state.holds = nil
                state.startsScene = nil
                state.sceneTitle = nil
                let signature = Signature(keyframe: state, appearance: appearance, base: base, baseDiameter: baseDiameter)
                guard self.rendered[keyframe.id] != signature else { continue }
                // Leave the GPU to a photo in progress.
                while isBusy() {
                    try? await Task.sleep(for: .milliseconds(250))
                    if Task.isCancelled { return }
                }
                let snapshot = workspace.snapshot(at: keyframe.poses, characterPoses: keyframe.characterPoses,
                                                  keyframedObjects: timeline.keyframedObjectIDs,
                                                  holds: timeline.heldProps(at: keyframe.time))
                guard let image = try? await CompositionRenderer().render(
                    snapshot: snapshot, backdrop: workspace.backdrop, backdropPose: nil, background: background,
                    camera: workspace.previewCamera(), lighting: .studio, look: .plain,
                    width: Self.size.width, height: Self.size.height) else { continue }
                guard !Task.isCancelled else { return }
                self.images[keyframe.id] = UIImage(cgImage: image)
                self.rendered[keyframe.id] = signature
            }
        }
    }
}

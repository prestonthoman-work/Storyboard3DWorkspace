//
//  PoseTarget.swift
//  Storyboard3DWorkspace
//

import RealityKit
import UIKit

/// What the pose target shows: which character, where, and in which pose.
struct PoseTargetKey: Equatable {
    var objectID: ObjectID
    var transform: Transform
    var pose: CharacterPose
    var name: String

    static func == (a: Self, b: Self) -> Bool {
        a.objectID == b.objectID && a.name == b.name && a.pose.matches(b.pose)
            && KeyframeTimeline.posesMatch([a.objectID: a.transform], [b.objectID: b.transform])
    }
}

extension WorkspaceScene {
    static let poseTargetColor = UIColor(red: 0.3, green: 0.9, blue: 1, alpha: 1)

    /// Shows a glowing see-through copy of a character in the pose it should take, pulsing
    /// gently, with an anchor over its head for a readout. Nil clears it.
    func setPoseTarget(_ target: (objectID: ObjectID, transform: Transform, pose: CharacterPose)?) {
        guard let target, let object = object(withID: target.objectID) else {
            // Already cleared (or fading out after a match): leave any fade to finish.
            guard poseTargetKey != nil else { return }
            poseTargetKey = nil
            poseTargetRoot.children.removeAll()
            return
        }
        let key = PoseTargetKey(objectID: target.objectID, transform: target.transform, pose: target.pose, name: object.name)
        guard key != poseTargetKey else { return }
        poseTargetKey = key

        poseTargetRoot.children.removeAll()
        let ghost = Entity()
        ghost.transform = target.transform
        for child in object.children where child.name != Self.selectionIndicatorName {
            let copy = child.clone(recursive: true)
            Self.stripForGhost(copy)
            CharacterBuilder.apply(target.pose, to: copy)
            Self.tint(copy, with: Self.poseTargetColor)
            ghost.addChild(copy)
        }
        ghost.components.set(OpacityComponent(opacity: 0.4))
        if SceneFeedback.isEnabled {
            let pulse = FromToByAnimation<Float>(from: 0.25, to: 0.55, duration: 0.9, timing: .easeInOut,
                                                 bindTarget: .opacity, repeatMode: .autoReverse)
            if let animation = try? AnimationResource.generate(with: pulse) {
                ghost.playAnimation(animation)
            }
        }
        poseTargetRoot.addChild(ghost)

        // Over the head, in the objects' space (not scaled with the character).
        let top = Self.geometryBounds(of: object).map { $0.max.y * target.transform.scale.y } ?? 0.06
        poseTargetLabelAnchor.position = target.transform.translation + [0, top + 0.02, 0]
        poseTargetRoot.addChild(poseTargetLabelAnchor)
    }

    /// Fades the pose target out, then clears it.
    func dismissPoseTarget() {
        guard let ghost = poseTargetRoot.children.first(where: { $0 !== poseTargetLabelAnchor }) else {
            setPoseTarget(nil)
            return
        }
        poseTargetKey = nil
        poseTargetLabelAnchor.removeFromParent()
        let fade = FromToByAnimation<Float>(to: 0, duration: 0.35, timing: .easeOut, bindTarget: .opacity, fillMode: .forwards)
        if SceneFeedback.isEnabled, let animation = try? AnimationResource.generate(with: fade) {
            ghost.stopAllAnimations()
            ghost.playAnimation(animation)
            Task { @MainActor [weak ghost] in
                try? await Task.sleep(for: .milliseconds(400))
                ghost?.removeFromParent()
            }
        } else {
            ghost.removeFromParent()
        }
    }

    private static func tint(_ entity: Entity, with color: UIColor) {
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { _ in UnlitMaterial(color: color) }
            entity.components.set(model)
        }
        for child in entity.children { tint(child, with: color) }
    }
}

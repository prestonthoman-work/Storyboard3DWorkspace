//
//  ProjectState.swift
//  Storyboard3DWorkspace
//

import Foundation
import RealityKit

/// A complete, value-type snapshot of the project's editable content: the base, every
/// object and its pose, the keyframes, and the photo library's attachments.
///
/// Undo keeps a stack of these, and saving writes one to disk. Image data isn't stored
/// here: photos are referenced by ID, and their pixels live in `PhotoLibrary` and on disk.
struct ProjectState: Codable, Equatable {
    struct Base: Codable, Equatable {
        var name: String
        var recipe: ModelRecipe
        /// Nil for a template; otherwise who generated it.
        var generatedBy: ModelSource?
        var diameterCentimeters: Double
        /// How far the base is spun, in radians. Optional so older projects still load.
        var spinRadians: Float?
    }

    struct Object: Codable, Equatable {
        var id: ObjectID
        var name: String
        var source: ModelSource
        var recipe: ModelRecipe
        var transform: CodableTransform
        var isVisible: Bool
        /// A character's body pose. Nil for ordinary objects.
        var characterPose: CharacterPose?
        /// The character and hand holding this object, if one is. Optional so projects saved
        /// before props could be held still load.
        var hold: Hold?
        /// What this character keeps looking at, if anything. Optional so older projects load.
        var lookTarget: ObjectID?
        /// Whether this character walks when it moves between keyframes. Optional so older projects load.
        var walks: Bool?
        /// Protected from editing on its own (Lock Object). Optional so older projects load.
        var isLocked: Bool?
    }

    struct KeyframeState: Codable, Equatable {
        var id: Keyframe.ID
        var time: TimeInterval
        var poses: [ObjectID: CodableTransform]
        /// Optional so projects saved before notes existed still load.
        var note: String?
        // Optional so projects saved before the storyboard's dialogue and action boxes still load.
        var dialogue: String?
        var action: String?
        var shotType: ShotType?
        // Optional so projects saved before characters existed still load.
        var characterPoses: [ObjectID: CharacterPose]?
        var holds: Bool?
        var heldProps: [ObjectID: Hold]?
        var startsScene: Bool?
        var sceneTitle: String?
        /// The shot's camera composition. Optional so projects saved before shot cameras load.
        var shot: ShotCamera?
        var cameraMoves: Bool?
    }

    struct Photo: Codable, Equatable {
        var id: CapturedPhoto.ID
        var takenAt: Date
        var lens: CaptureLens
        var assignment: CapturedPhoto.Assignment
        // Optional so projects saved before these existed still load.
        var camera: CaptureCamera?
        var lighting: LightingPreset?
        var backdropPose: CodableTransform?
        var look: CaptureLook?
        /// The shot camera it was taken with, in the set's space. Nil for photos taken from
        /// the viewer's head, before the shot camera existed.
        var shot: ShotCamera?
    }

    var base: Base
    var objects: [Object]
    var keyframes: [KeyframeState]
    var selectedKeyframeID: Keyframe.ID?
    var photos: [Photo]
    var primaryPhotoIDs: [Keyframe.ID: CapturedPhoto.ID]
    /// Lock Scene: every object is protected from editing, whatever its own lock says.
    /// Optional so older projects load.
    var isSceneLocked: Bool? = nil
    /// The shot camera as it's placed now, which may differ from the selected shot's saved
    /// composition until it's updated. Optional so older projects load.
    var shotCamera: ShotCamera? = nil

    /// A new project: the Grass base at the default size, and nothing else.
    static let empty = ProjectState(
        base: Base(name: BaseTemplate.grass.name, recipe: .baseTemplate(BaseTemplate.grass.rawValue),
                   generatedBy: nil, diameterCentimeters: BaseSizeLimits.defaultWidth),
        objects: [], keyframes: [], selectedKeyframeID: nil, photos: [], primaryPhotoIDs: [:]
    )
}

/// `Transform` in a form that can be saved.
struct CodableTransform: Codable, Equatable {
    var translation: SIMD3<Float>
    /// Quaternion as (x, y, z, w).
    var rotation: SIMD4<Float>
    var scale: SIMD3<Float>

    init(_ transform: Transform) {
        translation = transform.translation
        rotation = transform.rotation.vector
        scale = transform.scale
    }

    var transform: Transform {
        Transform(scale: scale, rotation: simd_quatf(vector: rotation), translation: translation)
    }
}

extension Keyframe {
    init(_ state: ProjectState.KeyframeState) {
        self.init(id: state.id, time: state.time, poses: state.poses.mapValues(\.transform), note: state.note ?? "",
                  dialogue: state.dialogue ?? "", action: state.action ?? "",
                  shotType: state.shotType, characterPoses: state.characterPoses ?? [:], holds: state.holds ?? false,
                  heldProps: state.heldProps ?? [:], startsScene: state.startsScene ?? false,
                  sceneTitle: state.sceneTitle ?? "", shot: state.shot, cameraMoves: state.cameraMoves ?? false)
    }
}

extension ProjectState.KeyframeState {
    init(_ keyframe: Keyframe) {
        self.init(id: keyframe.id, time: keyframe.time, poses: keyframe.poses.mapValues { CodableTransform($0) },
                  note: keyframe.note.isEmpty ? nil : keyframe.note,
                  dialogue: keyframe.dialogue.isEmpty ? nil : keyframe.dialogue,
                  action: keyframe.action.isEmpty ? nil : keyframe.action, shotType: keyframe.shotType,
                  characterPoses: keyframe.characterPoses.isEmpty ? nil : keyframe.characterPoses,
                  holds: keyframe.holds ? true : nil,
                  heldProps: keyframe.heldProps.isEmpty ? nil : keyframe.heldProps,
                  startsScene: keyframe.startsScene ? true : nil,
                  sceneTitle: keyframe.sceneTitle.isEmpty ? nil : keyframe.sceneTitle,
                  shot: keyframe.shot, cameraMoves: keyframe.cameraMoves ? true : nil)
    }
}

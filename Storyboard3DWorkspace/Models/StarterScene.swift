//
//  StarterScene.swift
//  Storyboard3DWorkspace
//

import Foundation
import simd

/// A ready-made set to start a project from, so the first minute is spent framing shots
/// instead of placing every object by hand.
enum StarterScene: String, CaseIterable, Identifiable {
    /// The prepared demonstration: a set, two characters, and a short scene already blocked
    /// out in keyframes, with the set's props locked so only the characters move.
    case walkHome
    case blank
    case streetCorner
    case backyard

    var id: String { rawValue }

    struct Placement {
        let kind: SampleObjectCatalog.Kind
        /// Position on the base, in meters from its center (x right, z toward the viewer).
        let x: Float
        let z: Float
        var yawDegrees: Float = 0
        var color: String? = nil
        var name: String? = nil
        /// Where it is in the second keyframe, if it moves.
        var movesTo: SIMD2<Float>? = nil
    }

    /// A character in a starter, and where it is and how it's posed in each shot.
    struct CastMember {
        let kind: CharacterKind
        let name: String
        var color: String? = nil
        /// One per shot, in order.
        let beats: [Beat]
        /// Keeps its head turned toward another cast member, by name.
        var looksAt: String? = nil
        /// Walks when it moves from one shot's spot to the next.
        var walks = false
    }

    struct Beat {
        let x: Float
        let z: Float
        /// Which way it faces: 0 faces the viewer, 90 faces right (+x).
        let yawDegrees: Float
        let pose: PosePreset
    }

    /// One keyframe of a starter that comes blocked out.
    struct Shot {
        let time: TimeInterval
        let shotType: ShotType
        let note: String
    }

    var name: String {
        switch self {
        case .walkHome: "The Walk Home"
        case .blank: "Blank"
        case .streetCorner: "Street Corner"
        case .backyard: "Backyard"
        }
    }

    var subtitle: String {
        switch self {
        case .walkHome: "Two characters and four shots, ready to explore"
        case .blank: "An empty base, ready for anything"
        case .streetCorner: "City block with a car already in motion"
        case .backyard: "A house, a fence, and a garden"
        }
    }

    var symbol: String {
        switch self {
        case .walkHome: "figure.and.child.holdinghands"
        case .blank: "circle.dashed"
        case .streetCorner: "car.side"
        case .backyard: "house"
        }
    }

    var template: BaseTemplate {
        switch self {
        case .blank, .backyard, .walkHome: .grass
        case .streetCorner: .streets
        }
    }

    var placements: [Placement] {
        switch self {
        case .blank:
            []
        case .walkHome:
            [
                Placement(kind: .house, x: -0.11, z: -0.11, yawDegrees: 18),
                Placement(kind: .tree, x: 0.12, z: -0.12),
                Placement(kind: .tree, x: -0.21, z: -0.01, color: "orange"),
                Placement(kind: .tree, x: 0.21, z: 0.04),
                Placement(kind: .fence, x: 0.0, z: -0.2),
                Placement(kind: .fence, x: 0.1, z: -0.18, yawDegrees: -14),
                Placement(kind: .shrub, x: -0.03, z: -0.06),
                Placement(kind: .shrub, x: 0.15, z: 0.15),
                Placement(kind: .rock, x: -0.15, z: 0.15),
                Placement(kind: .lamp, x: 0.1, z: 0.02, name: "Lamp Post"),
            ]
        case .streetCorner:
            [
                Placement(kind: .building, x: -0.13, z: -0.13),
                Placement(kind: .building, x: 0.04, z: -0.16, yawDegrees: 8, color: "blue"),
                Placement(kind: .house, x: 0.17, z: -0.09, yawDegrees: -20),
                Placement(kind: .lamp, x: -0.09, z: 0.06),
                Placement(kind: .lamp, x: 0.11, z: 0.06),
                Placement(kind: .tree, x: -0.15, z: 0.17),
                Placement(kind: .tree, x: 0.2, z: 0.07),
                Placement(kind: .shrub, x: 0.0, z: 0.16),
                Placement(kind: .car, x: -0.17, z: -0.02, name: "Hero Car", movesTo: [0.15, -0.02]),
            ]
        case .backyard:
            [
                Placement(kind: .house, x: 0, z: -0.12),
                Placement(kind: .fence, x: -0.12, z: 0.17),
                Placement(kind: .fence, x: 0.0, z: 0.19),
                Placement(kind: .fence, x: 0.12, z: 0.17),
                Placement(kind: .tree, x: -0.18, z: -0.04),
                Placement(kind: .tree, x: 0.18, z: -0.02, color: "orange"),
                Placement(kind: .shrub, x: -0.08, z: 0.03),
                Placement(kind: .shrub, x: 0.09, z: 0.05),
                Placement(kind: .rock, x: 0.03, z: 0.1),
            ]
        }
    }

    /// Characters already on the set, posed shot by shot.
    var cast: [CastMember] {
        switch self {
        case .walkHome:
            [
                CastMember(kind: .mannequin, name: "Leo", color: "blue", beats: [
                    Beat(x: 0.075, z: 0.06, yawDegrees: -60, pose: .armsCrossed),
                    Beat(x: 0.075, z: 0.06, yawDegrees: -80, pose: .waving),
                    Beat(x: 0.07, z: 0.06, yawDegrees: -90, pose: .reaching),
                    // Left for the viewer to pose: see `yourShot`.
                    Beat(x: 0.06, z: 0.06, yawDegrees: -90, pose: .standing),
                ], looksAt: "Ava"),
                CastMember(kind: .child, name: "Ava", color: "orange", beats: [
                    Beat(x: -0.11, z: 0.075, yawDegrees: 170, pose: .lookingBack),
                    Beat(x: -0.11, z: 0.075, yawDegrees: 90, pose: .waving),
                    Beat(x: -0.03, z: 0.07, yawDegrees: 90, pose: .running),
                    Beat(x: 0.03, z: 0.065, yawDegrees: 90, pose: .reaching),
                ], walks: true),
            ]
        default:
            []
        }
    }

    /// The keyframes a blocked-out starter comes with. Empty for the others.
    var shots: [Shot] {
        switch self {
        case .walkHome:
            [
                Shot(time: 0, shotType: .establishing, note: "Leo waits by the lamp post. Ava lingers by the garden."),
                Shot(time: 1.5, shotType: .wide, note: "Ava spots Leo and waves. He waves back."),
                Shot(time: 2.7, shotType: .medium, note: "She runs across the yard toward him."),
                Shot(time: 3.7, shotType: .closeUp, note: "Leo kneels to catch her."),
            ]
        default:
            []
        }
    }

    /// The scene heading on the first shot, like a script's.
    var sceneTitle: String? {
        switch self {
        case .walkHome: "Front Yard, Evening"
        default: nil
        }
    }

    /// The shot the demo leaves for the viewer: one character to pose to match a target
    /// before photographing it. The other shots come with photos.
    struct YourShot {
        /// Index into `shots`.
        let shot: Int
        /// Name of the cast member to pose.
        let character: String
        /// Where it should end up, and how it should be posed.
        let target: Beat
    }

    var yourShot: YourShot? {
        switch self {
        case .walkHome:
            YourShot(shot: 3, character: "Leo", target: Beat(x: 0.06, z: 0.06, yawDegrees: -90, pose: .crouching))
        default:
            nil
        }
    }

    /// A camera for a ready-made photo, in the base's own space (meters; x right, y up,
    /// z toward the base's front), so it frames the set wherever the base is placed.
    struct PhotoAngle {
        let eye: SIMD3<Float>
        let target: SIMD3<Float>
        var lens: CaptureLens = .standard
    }

    /// Photos that come with the starter, by shot index. The shot in `yourShot` has none.
    var photoAngles: [Int: PhotoAngle] {
        switch self {
        case .walkHome:
            [
                0: PhotoAngle(eye: [0.05, 0.22, 0.52], target: [0, 0.03, -0.02]),
                1: PhotoAngle(eye: [-0.02, 0.07, 0.38], target: [-0.02, 0.03, 0.05]),
                2: PhotoAngle(eye: [0.0, 0.045, 0.26], target: [0.02, 0.028, 0.065], lens: .normal),
            ]
        default:
            [:]
        }
    }

    /// Comes with characters posed shot by shot, named after the starter.
    var isPrepared: Bool { !cast.isEmpty }

    /// The set's props start locked, so they can't be knocked over while the characters are posed.
    var locksProps: Bool { self == .walkHome }

    /// Starters with motion come with keyframes so playback works right away.
    var isAnimated: Bool { !shots.isEmpty || placements.contains { $0.movesTo != nil } }
}

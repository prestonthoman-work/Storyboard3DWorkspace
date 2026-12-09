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

    /// One keyframe of a starter that comes blocked out, with its storyboard boxes filled in.
    struct Shot {
        let time: TimeInterval
        let shotType: ShotType
        /// What's said. Empty for a silent shot.
        var dialogue = ""
        /// What happens and how the characters are posed.
        var action = ""
        /// Anything else for the crew: camera, timing, sound.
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
        case .walkHome: "Watch a short scene, then make a shot of your own"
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
                    Beat(x: 0.06, z: 0.06, yawDegrees: -90, pose: .crouching),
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
                Shot(time: 0, shotType: .establishing,
                     dialogue: "(No dialogue. Crickets, a dog barking down the street.)",
                     action: "Leo waits by the lamp post, arms crossed. Ava lingers by the garden, looking back at the house.",
                     note: "Open on the whole yard so we know where everyone is. Hold a beat before anyone moves."),
                Shot(time: 1.5, shotType: .wide,
                     dialogue: "AVA: Dad! You're home!\nLEO: There she is!",
                     action: "Ava turns, spots Leo, and waves with her whole arm. Leo uncrosses his arms and waves back.",
                     note: "Camera low, at Ava's height, so the yard feels big to her."),
                Shot(time: 2.7, shotType: .medium,
                     dialogue: "(Ava giggles as she runs.)",
                     action: "Ava sprints across the grass toward Leo. Leo leans forward and starts to reach for her.",
                     note: "Follow Ava as she runs. Keep Leo on the right edge of the frame."),
                Shot(time: 3.7, shotType: .closeUp,
                     dialogue: "LEO: Gotcha!",
                     action: "Leo crouches down low to catch her. Ava reaches up for a hug.",
                     note: "The payoff. Get in close on the catch and hold on the hug before cutting."),
            ]
        default:
            []
        }
    }

    /// The storyboard boxes for a starter whose shots come from a moving prop instead of
    /// `shots`: the first before it moves, the second after.
    var motionShots: [Shot] {
        switch self {
        case .streetCorner:
            [
                Shot(time: 0, shotType: .establishing,
                     dialogue: "(City noise: traffic, a distant horn.)",
                     action: "The hero car idles at the left end of the block, under the lamp posts.",
                     note: "Show the whole corner so the car's path is clear."),
                Shot(time: 1, shotType: .wide,
                     dialogue: "(Engine revs as it pulls away.)",
                     action: "The car drives across the block and stops at the far corner.",
                     note: "Keep the camera still and let the car cross the frame."),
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

    /// The demo's short activity, after the prepared shots play: the viewer adds a shot of
    /// their own, poses one character in it with one tap, and photographs it.
    struct DemoActivity {
        /// Name of the cast member to pose.
        let character: String
        let pose: PosePreset
        /// The step in plain words, like "Make Ava wave goodbye."
        let instruction: String
        /// The new shot's storyboard boxes, filled in when it's added, so the viewer sees
        /// their panel read like the others.
        let dialogue: String
        let action: String
        let note: String
    }

    var demoActivity: DemoActivity? {
        switch self {
        case .walkHome:
            DemoActivity(character: "Ava", pose: .waving, instruction: "Make Ava wave goodbye.",
                         dialogue: "AVA: Bye, everyone!",
                         action: "Ava waves goodbye while Leo is still crouched beside her.",
                         note: "The last panel: hold on the wave, then cut to black.")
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

    /// Photos that come with the starter, by shot index.
    var photoAngles: [Int: PhotoAngle] {
        switch self {
        case .walkHome:
            [
                0: PhotoAngle(eye: [0.05, 0.22, 0.52], target: [0, 0.03, -0.02]),
                1: PhotoAngle(eye: [-0.02, 0.07, 0.38], target: [-0.02, 0.03, 0.05]),
                2: PhotoAngle(eye: [0.0, 0.045, 0.26], target: [0.02, 0.028, 0.065], lens: .normal),
                3: PhotoAngle(eye: [-0.07, 0.055, 0.30], target: [0.035, 0.028, 0.065], lens: .normal),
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

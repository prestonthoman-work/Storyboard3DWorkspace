//
//  ShotCamera.swift
//  Storyboard3DWorkspace
//

import Foundation
import simd

/// The shot camera: an independently placed virtual camera that decides what a storyboard
/// photo shows. It's separate from the viewer, who explores the set freely; once placed, it
/// stays put however they move their head or walk around.
///
/// Stored in the set's own space (the space object poses use: the base's center at the
/// origin, y = 0 on its top surface, turning with the base when it's spun), so moving or
/// spinning the whole set to inspect it keeps the camera-to-subject relationship.
///
/// Its horizon is always level, like a camera on a tripod head: it pans and tilts but
/// never rolls.
nonisolated struct ShotCamera: Codable, Equatable {
    /// Where the lens is, in meters, in the set's space.
    var position: SIMD3<Float>
    /// The camera looks down its local -Z with +Y up.
    var orientation: simd_quatf
    var lens: CaptureLens
    /// The frame shape (aspect ratio).
    var format: FrameFormat
    /// The photographic backdrop behind the set in this shot. Nil uses the project's backdrop
    /// (the single backdrop projects had before each shot chose its own, else the sky).
    var backdrop: ShotBackdrop?

    init(position: SIMD3<Float>, orientation: simd_quatf, lens: CaptureLens = .standard, format: FrameFormat = .widescreen,
         backdrop: ShotBackdrop? = nil) {
        self.position = position
        self.orientation = orientation
        self.lens = lens
        self.format = format
        self.backdrop = backdrop
    }

    /// A camera at `position`, turned `pan` degrees (0 looks toward the set's back, -Z;
    /// positive turns left) and tilted `tilt` degrees (positive looks up).
    init(position: SIMD3<Float>, pan: Float, tilt: Float, lens: CaptureLens = .standard, format: FrameFormat = .widescreen,
         backdrop: ShotBackdrop? = nil) {
        self.init(position: position, orientation: Self.orientation(pan: pan, tilt: tilt), lens: lens, format: format,
                  backdrop: backdrop)
    }

    /// Stands at `eye` and looks straight at `target`, both in the set's space.
    static func looking(from eye: SIMD3<Float>, at target: SIMD3<Float>, lens: CaptureLens = .standard,
                        format: FrameFormat = .widescreen) -> ShotCamera {
        var camera = ShotCamera(position: eye, pan: 0, tilt: 0, lens: lens, format: format)
        camera.aim(at: target)
        return camera
    }

    // MARK: Pan and tilt

    static let tiltRange: ClosedRange<Float> = -85...85

    static func orientation(pan: Float, tilt: Float) -> simd_quatf {
        let clampedTilt = min(max(tilt, tiltRange.lowerBound), tiltRange.upperBound)
        return simd_quatf(angle: pan * .pi / 180, axis: [0, 1, 0])
            * simd_quatf(angle: clampedTilt * .pi / 180, axis: [1, 0, 0])
    }

    /// The direction the lens points, in the set's space.
    var forward: SIMD3<Float> { simd_normalize(orientation.act([0, 0, -1])) }

    /// Degrees turned about the vertical, -180 to 180. 0 looks toward the set's back (-Z).
    var pan: Float {
        get {
            let f = forward
            // Looking straight up or down, the heading comes from the camera's top instead.
            let heading = SIMD2(f.x, f.z)
            if simd_length(heading) < 1e-4 {
                let up = orientation.act([0, 1, 0])
                return atan2(up.x * (f.y > 0 ? 1 : -1), up.z * (f.y > 0 ? 1 : -1)) * 180 / .pi
            }
            return atan2(-f.x, -f.z) * 180 / .pi
        }
        set { orientation = Self.orientation(pan: newValue, tilt: tilt) }
    }

    /// Degrees up (positive) or down (negative) from level.
    var tilt: Float {
        get { asin(min(max(forward.y, -1), 1)) * 180 / .pi }
        set { orientation = Self.orientation(pan: pan, tilt: newValue) }
    }

    /// Turns the camera to look at a point in the set's space, keeping the horizon level.
    mutating func aim(at target: SIMD3<Float>) {
        let direction = target - position
        guard simd_length(direction) > 1e-5 else { return }
        let d = simd_normalize(direction)
        let pan = atan2(-d.x, -d.z) * 180 / .pi
        let tilt = asin(min(max(d.y, -1), 1)) * 180 / .pi
        orientation = Self.orientation(pan: pan, tilt: tilt)
    }

    /// Removes any roll, keeping where the camera points.
    var leveled: ShotCamera {
        var camera = self
        camera.orientation = Self.orientation(pan: pan, tilt: tilt)
        return camera
    }

    // MARK: Height and distance

    /// Moves along the line from `subject` through the camera to `distance` meters away from
    /// it, keeping where the camera points.
    mutating func setDistance(_ distance: Float, from subject: SIMD3<Float>) {
        var away = position - subject
        if simd_length(away) < 1e-5 { away = -forward }
        position = subject + simd_normalize(away) * max(distance, Self.minimumDistance)
    }

    /// The closest the camera gets to its subject, so it never ends up inside it.
    static let minimumDistance: Float = 0.03

    // MARK: World space

    /// The camera in the room, given the set's transform in the room (`objectsContainer`'s
    /// world matrix).
    func captureCamera(setToWorld: simd_float4x4) -> CaptureCamera {
        let world = setToWorld * SIMD4(position, 1)
        let rotation = simd_quatf(Self.rotationPart(of: setToWorld))
        return CaptureCamera(position: SIMD3(world.x, world.y, world.z),
                             orientation: simd_normalize(rotation * orientation), lens: lens)
    }

    /// The set-space camera for a camera in the room, such as the viewer's head (Use My View).
    /// Any roll is removed so the horizon stays level.
    init(world camera: CaptureCamera, setToWorld: simd_float4x4, format: FrameFormat) {
        let toSet = setToWorld.inverse
        let local = toSet * SIMD4(camera.position, 1)
        let rotation = simd_quatf(Self.rotationPart(of: toSet))
        self.init(position: SIMD3(local.x, local.y, local.z),
                  orientation: simd_normalize(rotation * camera.orientation), lens: camera.lens, format: format)
        self = leveled
    }

    /// The rotation in a rigid transform (ignoring scale, which the set never has).
    private static func rotationPart(of matrix: simd_float4x4) -> simd_float3x3 {
        func axis(_ column: SIMD4<Float>) -> SIMD3<Float> {
            let v = SIMD3(column.x, column.y, column.z)
            let length = simd_length(v)
            return length > 1e-6 ? v / length : v
        }
        return simd_float3x3(columns: (axis(matrix.columns.0), axis(matrix.columns.1), axis(matrix.columns.2)))
    }

    // MARK: Defaults

    /// A sensible starting composition: in front of the set (its +Z side), a little above the
    /// figures, looking at the middle of the set. Used for new projects and for shots saved
    /// before cameras were.
    static func standard(baseRadius: Float, lens: CaptureLens = .standard, format: FrameFormat = .widescreen) -> ShotCamera {
        let radius = max(baseRadius, 0.08)
        let distance = max(0.22, radius * 1.35)
        let eye = SIMD3<Float>(0, distance * 0.32, distance)
        return .looking(from: eye, at: [0, 0.03, 0], lens: lens, format: format)
    }

    // MARK: Comparing and blending

    /// Within a millimeter and about a tenth of a degree, with the same lens, frame, and backdrop.
    func matches(_ other: ShotCamera) -> Bool {
        lens == other.lens && format == other.format && backdrop == other.backdrop
            && simd_distance(position, other.position) < 0.001
            && abs(simd_dot(orientation.vector, other.orientation.vector)) > 0.999_999
    }

    /// Partway from `self` to `other` (eased by the caller). The lens's field of view blends
    /// smoothly; the frame shape and backdrop switch halfway.
    func interpolated(to other: ShotCamera, _ t: Float) -> ShotCamera {
        let focal = Float(lens.focalLength) + (Float(other.lens.focalLength) - Float(lens.focalLength)) * t
        return ShotCamera(position: mix(position, other.position, t: t),
                          orientation: simd_slerp(orientation, other.orientation, t),
                          lens: CaptureLens(Int(focal.rounded())), format: t < 0.5 ? format : other.format,
                          backdrop: t < 0.5 ? backdrop : other.backdrop)
    }

    // MARK: Saving

    private enum CodingKeys: String, CodingKey { case position, rotation, lens, format, backdrop }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        position = try container.decode(SIMD3<Float>.self, forKey: .position)
        orientation = simd_normalize(simd_quatf(vector: try container.decode(SIMD4<Float>.self, forKey: .rotation)))
        lens = try container.decodeIfPresent(CaptureLens.self, forKey: .lens) ?? .standard
        format = try container.decodeIfPresent(FrameFormat.self, forKey: .format) ?? .widescreen
        backdrop = try container.decodeIfPresent(ShotBackdrop.self, forKey: .backdrop)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(position, forKey: .position)
        try container.encode(orientation.vector, forKey: .rotation)
        try container.encode(lens, forKey: .lens)
        try container.encode(format, forKey: .format)
        try container.encodeIfPresent(backdrop, forKey: .backdrop)
    }

    /// A short summary for the panel, like "35 mm · 16:9".
    var summary: String { "\(lens.label) · \(format.label)" }
}

extension ShotCamera: CustomStringConvertible {
    var description: String {
        String(format: "ShotCamera(%.3f, %.3f, %.3f; pan %.1f°, tilt %.1f°; %@)",
               position.x, position.y, position.z, pan, tilt, summary)
    }
}

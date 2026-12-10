//
//  CameraPath.swift
//  Storyboard3DWorkspace
//

import Foundation
import simd

/// A camera move through the keyframes: each keyframe's shot camera is a stop. The camera
/// cuts from one stop to the next unless a stop asks to glide, using the same easing the
/// objects use.
struct CameraPath {
    struct Stop {
        let time: TimeInterval
        let camera: CaptureCamera
        /// Glide to the next stop. When false the camera holds this framing, then cuts.
        var movesToNext = true
    }

    /// One frame's camera. `verticalFOV` changes smoothly between lenses; `camera.lens` is the
    /// wider of the two neighboring lenses, so anything sized for it still covers the frame.
    struct Frame {
        let camera: CaptureCamera
        let verticalFOV: Float
    }

    let stops: [Stop]

    init(stops: [Stop]) {
        self.stops = stops.sorted { $0.time < $1.time }
    }

    var isEmpty: Bool { stops.isEmpty }

    func frame(at time: TimeInterval) -> Frame? {
        guard let first = stops.first, let last = stops.last else { return nil }
        if time <= first.time { return Frame(camera: first.camera, verticalFOV: first.camera.lens.verticalFOV) }
        if time >= last.time { return Frame(camera: last.camera, verticalFOV: last.camera.lens.verticalFOV) }
        guard let nextIndex = stops.firstIndex(where: { $0.time > time }), nextIndex > 0 else { return nil }

        let from = stops[nextIndex - 1]
        let to = stops[nextIndex]
        guard from.movesToNext else { return Frame(camera: from.camera, verticalFOV: from.camera.lens.verticalFOV) }
        let linear = Float((time - from.time) / (to.time - from.time))
        let eased = linear * linear * (3 - 2 * linear)

        let wider = from.camera.lens.focalLength <= to.camera.lens.focalLength ? from.camera.lens : to.camera.lens
        let camera = CaptureCamera(
            position: mix(from.camera.position, to.camera.position, t: eased),
            orientation: simd_slerp(from.camera.orientation, to.camera.orientation, eased),
            lens: wider
        )
        let fov = from.camera.lens.verticalFOV + (to.camera.lens.verticalFOV - from.camera.lens.verticalFOV) * eased
        return Frame(camera: camera, verticalFOV: fov)
    }
}

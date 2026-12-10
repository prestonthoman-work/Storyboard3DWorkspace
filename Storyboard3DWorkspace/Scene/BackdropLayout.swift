//
//  BackdropLayout.swift
//  Storyboard3DWorkspace
//

import simd

/// Backdrop measurements used by the renderer.
///
/// The backdrop is never shown in the room: it exists only in renders, behind the set as the
/// shot camera sees it. `size(forAspect:)` is the size the old room backdrop had, which
/// re-shooting a photo taken from the viewer's head (before the shot camera) still needs.
enum BackdropLayout {
    static let height: Float = 1.9
    static let maxWidth: Float = 4.5
    /// Gap between the far side of the scene and the backdrop, in meters.
    static let gapBehindTarget: Float = 0.9

    /// Plane size for an image of the given aspect ratio (width / height).
    static func size(forAspect aspect: Float) -> SIMD2<Float> {
        var height = Self.height
        var width = height * aspect
        if width > maxWidth {
            width = maxWidth
            height = width / aspect
        }
        return [width, height]
    }
}

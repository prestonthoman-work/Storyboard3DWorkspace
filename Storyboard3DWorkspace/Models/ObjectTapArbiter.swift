//
//  ObjectTapArbiter.swift
//  Storyboard3DWorkspace
//

import Foundation
import simd

/// Tells a deliberate double-tap on an object apart from grabbing it.
///
/// On the headset every pinch on an object starts a system manipulation, which can keep a
/// tap gesture from ever being recognized. So taps are read from the pinches themselves: the
/// scene reports each pinch's start, travel, and release here. (Tap gestures that do arrive
/// are counted only when no pinch already counted them.)
///
/// - A pinch that carries the object farther than its drag threshold, resizes it, or lasts
///   longer than `maxTapDuration` is a grab. Its release is not a tap, and it cancels any first tap.
/// - A pinch that starts within `regrabWindow` of letting go of a drag is a re-grab. It
///   selects like any tap but can't begin a double-tap.
/// - Two taps on the same object within `doubleTapInterval`, with no grab between, are a
///   double-tap.
struct ObjectTapArbiter {
    /// Object travel (meters) that turns a pinch into a drag when the viewer's position isn't
    /// known. A pinch from across the room carries the object several times as far as the
    /// hand moves, so the jitter of a quick pinch can travel a centimeter or more.
    static let dragDistance: Float = 0.015
    /// Object travel, as an angle seen from the viewer (radians), that turns a pinch into a
    /// drag. About 1.5°: well past pinch jitter at any distance, well short of a real move.
    static let dragAngle: Float = 0.026
    /// A two-handed resize this large (as a fraction) is a grab, too.
    static let scaleChange: Float = 0.03
    /// Longer than this and a pinch is a hold, not a tap.
    static let maxTapDuration: TimeInterval = 0.6
    /// The most time between the releases of the two taps of a double-tap. Pinches are slower
    /// than mouse clicks; a relaxed double pinch takes about half a second.
    static let doubleTapInterval: TimeInterval = 0.6
    /// A pinch starting this soon after a drag ends is taken as grabbing again.
    static let regrabWindow: TimeInterval = 0.35

    enum TapKind: Equatable {
        /// Select the object.
        case single
        /// Select the object and change its color.
        case double
    }

    private struct Pinch {
        var object: ObjectID
        var start: Date
        var startPosition: SIMD3<Float>
        var startScale: Float
        /// How far the object can travel before this pinch is a drag.
        var dragThreshold: Float
        var end: Date?
        var isDrag = false
        /// Began right after letting go of a drag.
        var isRegrab = false

        func duration(at now: Date) -> TimeInterval { (end ?? now).timeIntervalSince(start) }
    }

    private var pinch: Pinch?
    private var lastDragEnd: Date?
    /// A first tap waiting for a second.
    private var pendingTap: (object: ObjectID, time: Date)?

    /// A gesture tap this soon after a pinch on the same object is the same tap, already counted.
    static let duplicateWindow: TimeInterval = 0.5

    /// Whether the current pinch has become a drag.
    var isDragging: Bool { pinch.map { $0.end == nil && $0.isDrag } ?? false }

    /// - Parameter viewer: The viewer's head position, when tracked. Farther objects get a
    ///   larger drag threshold, since a pinch carries them farther.
    mutating func pinchBegan(on object: ObjectID, at time: Date, position: SIMD3<Float>, scale: Float,
                             viewer: SIMD3<Float>? = nil) {
        let isRegrab = lastDragEnd.map { time.timeIntervalSince($0) < Self.regrabWindow } ?? false
        pinch = Pinch(object: object, start: time, startPosition: position, startScale: max(scale, 1e-6),
                      dragThreshold: Self.dragThreshold(at: position, viewer: viewer), isRegrab: isRegrab)
    }

    static func dragThreshold(at position: SIMD3<Float>, viewer: SIMD3<Float>?) -> Float {
        guard let viewer else { return dragDistance }
        return max(dragDistance, simd_distance(position, viewer) * dragAngle)
    }

    /// The object moved in the hand. Returns true the moment the pinch becomes a drag.
    @discardableResult
    mutating func pinchMoved(on object: ObjectID, position: SIMD3<Float>, scale: Float) -> Bool {
        guard var current = pinch, current.object == object, current.end == nil, !current.isDrag else { return false }
        let travel = simd_distance(position, current.startPosition)
        let resize = abs(scale / current.startScale - 1)
        guard travel > current.dragThreshold || resize > Self.scaleChange else { return false }
        current.isDrag = true
        pinch = current
        // Dragging means this wasn't the second half of a double-tap, or the first.
        pendingTap = nil
        return true
    }

    /// The pinch was let go. A short pinch that didn't move is a tap: returns what it means.
    /// Nil for a grab.
    @discardableResult
    mutating func pinchEnded(on object: ObjectID, at time: Date) -> TapKind? {
        guard var current = pinch, current.object == object, current.end == nil else { return nil }
        current.end = time
        if current.duration(at: time) > Self.maxTapDuration { current.isDrag = true }
        pinch = current
        if current.isDrag {
            lastDragEnd = time
            pendingTap = nil
            return nil
        }
        return register(tapOn: object, at: time, isRegrab: current.isRegrab)
    }

    /// A tap reported by the tap gesture. On the headset each tap also arrives as a pinch, which
    /// already counted it; this only counts taps that never started a pinch.
    mutating func gestureTap(on object: ObjectID, at time: Date) -> TapKind? {
        if let current = pinch, current.object == object,
           current.end.map({ time.timeIntervalSince($0) < Self.duplicateWindow }) ?? true {
            return nil
        }
        return register(tapOn: object, at: time, isRegrab: false)
    }

    private mutating func register(tapOn object: ObjectID, at time: Date, isRegrab: Bool) -> TapKind {
        if isRegrab {
            pendingTap = nil
            return .single
        }
        if let pending = pendingTap, pending.object == object,
           time.timeIntervalSince(pending.time) <= Self.doubleTapInterval,
           lastDragEnd.map({ $0 < pending.time }) ?? true {
            pendingTap = nil
            return .double
        }
        pendingTap = (object, time)
        return .single
    }

    /// Forget everything, such as when the selection is cleared from the panel.
    mutating func reset() {
        pinch = nil
        lastDragEnd = nil
        pendingTap = nil
    }
}

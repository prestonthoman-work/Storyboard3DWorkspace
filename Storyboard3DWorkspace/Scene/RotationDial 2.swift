//
//  RotationDial.swift
//  Storyboard3DWorkspace
//

import RealityKit
import UIKit

/// The markings that make a round platform read as something you can turn, shared by the
/// set's base and the Pose Studio stage so both speak the same language:
///
/// - On the part that turns: a tick every 15° (longer every 45°) and the angles 0°, 90°, 180°
///   and 270° written flat around it, in walnut on maple.
/// - On a fixed bezel outside it: a cyan pointer at the front, and a curved arrow either side
///   of it showing the platform turns both ways.
///
/// The angle written under the pointer is how far the platform has turned, so the markings and
/// the readout shown while turning always agree.
///
/// Angles go around from the front (+Z) toward +X, matching a turn of the platform about +Y:
/// a mark drawn at angle `a` sits under the pointer once the platform has turned by `-a`.
@MainActor
enum RotationDial {
    static let brass = UIColor(red: 0.74, green: 0.6, blue: 0.38, alpha: 1)
    static let brassBright = UIColor(red: 0.95, green: 0.80, blue: 0.52, alpha: 1)
    static let maple = UIColor(red: 0.84, green: 0.80, blue: 0.73, alpha: 1)
    static let walnut = UIColor(red: 0.27, green: 0.18, blue: 0.12, alpha: 1)
    static let walnutInk = UIColor(red: 0.33, green: 0.23, blue: 0.16, alpha: 1)
    static let bezel = UIColor(white: 0.13, alpha: 1)
    static let pointer = InteractionStyle.selection

    /// A point on a circle of `radius` at `angle` (from +Z toward +X), at height `y`.
    static func point(_ angle: Float, radius: Float, y: Float) -> SIMD3<Float> {
        SIMD3(sin(angle) * radius, y, cos(angle) * radius)
    }

    /// The angle printed at a mark drawn at `angle`: the turn that brings it under the pointer.
    static func label(forMarkAt angle: Float) -> String {
        "\(Int(AppModel.dialDegrees(-angle)))°"
    }

    // MARK: On the turning part

    /// Radial ticks every 15°, longer every 45°, standing just proud of `y`. Ticks start at
    /// `outerRadius` and run inward.
    static func ticks(outerRadius: Float, y: Float, minor: Float, major: Float, width: Float,
                      skippingLabels labelRadius: Float? = nil) -> MeshBuilder {
        var builder = MeshBuilder()
        for step in 0..<24 {
            let angle = Float(step) / 24 * 2 * .pi
            let isMajor = step % 3 == 0
            // Leave room for the written angles at the quarters.
            if step % 6 == 0, labelRadius != nil { continue }
            let length = isMajor ? major : minor
            let center = point(angle, radius: outerRadius - length / 2, y: y + 0.0004)
            builder.addBox(center: center, size: [width * (isMajor ? 1.4 : 1), 0.0008, length], yaw: angle)
        }
        return builder
    }

    /// 0°, 90°, 180° and 270° lying flat at `radius`, each reading upright from outside the
    /// platform when it's at the front. The 0° mark is in `frontColor`.
    static func labels(radius: Float, y: Float, size: Float, color: UIColor, frontColor: UIColor) -> Entity {
        let group = Entity()
        group.name = "DialLabels"
        let font = UIFont.systemFont(ofSize: CGFloat(size), weight: .bold)
        for quarter in 0..<4 {
            let angle = -Float(quarter) * .pi / 2
            let text = label(forMarkAt: angle)
            let mesh = MeshResource.generateText(text, extrusionDepth: 0.0004, font: font,
                                                 containerFrame: .zero, alignment: .center, lineBreakMode: .byClipping)
            let entity = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: quarter == 0 ? frontColor : color)])
            entity.name = "DialLabel\(text)"
            // Center the glyphs on the spot, then lay them flat with their tops toward the middle.
            let center = mesh.bounds.center
            let lay = simd_quatf(angle: angle, axis: [0, 1, 0]) * simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
            entity.orientation = lay
            entity.position = point(angle, radius: radius, y: y + 0.0006) - lay.act(SIMD3(center.x, center.y, 0))
            group.addChild(entity)
        }
        return group
    }

    // MARK: On the fixed bezel

    /// A flat wedge at the front pointing inward, its tip at `tip` from the center.
    static func pointerMesh(tip: Float, length: Float, width: Float, y: Float, thickness: Float = 0.0016) -> MeshBuilder {
        var builder = MeshBuilder()
        let a = SIMD3<Float>(0, 0, tip)
        let b = SIMD3<Float>(-width / 2, 0, tip + length)
        let c = SIMD3<Float>(width / 2, 0, tip + length)
        builder.addPrism([a, b, c], bottomY: y, topY: y + thickness)
        return builder
    }

    /// Two curved arrows either side of the front, along a circle of `radius`, each pointing
    /// away from the pointer: the platform turns either way.
    static func arrows(radius: Float, y: Float, width: Float, from start: Float, sweep: Float) -> MeshBuilder {
        var builder = MeshBuilder()
        for side: Float in [-1, 1] {
            let a0 = side * start
            let a1 = side * (start + sweep)
            builder.addArc(radius: radius, width: width, from: a0, to: a1, y: y)
            // The head, at the far end, pointing on around the circle.
            let tangent = SIMD3(cos(a1), 0, -sin(a1)) * side
            let outward = SIMD3(sin(a1), 0, cos(a1))
            let base = point(a1, radius: radius, y: 0)
            let tip = base + tangent * width * 2.2
            builder.addPrism([tip, base + outward * width * 1.4, base - outward * width * 1.4], bottomY: y, topY: y + 0.0008)
        }
        return builder
    }
}

extension MeshBuilder {
    /// A flat band along a circle, from angle `start` to `end` (from +Z toward +X).
    mutating func addArc(radius: Float, width: Float, from start: Float, to end: Float, y: Float, thickness: Float = 0.0008) {
        let steps = max(Int(abs(end - start) / (.pi / 48)), 2)
        for index in 0..<steps {
            let t0 = start + (end - start) * Float(index) / Float(steps)
            let t1 = start + (end - start) * Float(index + 1) / Float(steps)
            let inner0 = RotationDial.point(t0, radius: radius - width / 2, y: y + thickness)
            let outer0 = RotationDial.point(t0, radius: radius + width / 2, y: y + thickness)
            let inner1 = RotationDial.point(t1, radius: radius - width / 2, y: y + thickness)
            let outer1 = RotationDial.point(t1, radius: radius + width / 2, y: y + thickness)
            addTriangle(inner0, outer0, outer1, outward: [0, 1, 0])
            addTriangle(inner0, outer1, inner1, outward: [0, 1, 0])
        }
    }

    /// A flat triangle given some thickness, from `bottomY` to `topY`. The points' own
    /// heights are ignored.
    mutating func addPrism(_ points: [SIMD3<Float>], bottomY: Float, topY: Float) {
        let top = points.map { SIMD3($0.x, topY, $0.z) }
        let bottom = points.map { SIMD3($0.x, bottomY, $0.z) }
        addTriangle(top[0], top[1], top[2], outward: [0, 1, 0])
        addTriangle(bottom[0], bottom[1], bottom[2], outward: [0, -1, 0])
        let center = (top[0] + top[1] + top[2]) / 3
        for index in 0..<3 {
            let next = (index + 1) % 3
            let outward = (top[index] + top[next]) / 2 - center
            addTriangle(bottom[index], bottom[next], top[next], outward: outward)
            addTriangle(bottom[index], top[next], top[index], outward: outward)
        }
    }
}

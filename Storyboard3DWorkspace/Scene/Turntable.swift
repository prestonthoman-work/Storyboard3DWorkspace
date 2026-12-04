//
//  Turntable.swift
//  Storyboard3DWorkspace
//

import RealityKit
import UIKit

/// Marks the grippable band around the base's plinth.
struct TurntableGripComponent: Component {}

/// The base's spin, like a lazy susan: dragged directly, then coasting to a stop.
struct TurntableComponent: Component {
    /// Current heading in radians; unbounded, so it can turn any number of times.
    var angle: Float = 0
    /// Radians per second while coasting after a flick.
    var velocity: Float = 0
    var isDragging = false
    /// The last 15° step passed, for detent ticks.
    var lastDetent = 0

    static let detent: Float = .pi / 12
    /// How quickly a coasting spin slows, per second.
    static let friction: Float = 3.5
    static let maxVelocity: Float = 8
}

struct TurntableSystem: System {
    private static let query = EntityQuery(where: .has(TurntableComponent.self))

    init(scene: Scene) {}

    func update(context: SceneUpdateContext) {
        let deltaTime = Float(min(context.deltaTime, 1.0 / 30))
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard var turntable = entity.components[TurntableComponent.self],
                  !turntable.isDragging, turntable.velocity != 0 else { continue }
            turntable.angle += turntable.velocity * deltaTime
            turntable.velocity *= exp(-TurntableComponent.friction * deltaTime)
            if abs(turntable.velocity) < 0.08 { turntable.velocity = 0 }
            Turntable.apply(&turntable, to: entity)
            entity.components.set(turntable)
        }
    }
}

enum Turntable {
    /// Orients the turntable to its angle and ticks when it crosses a 15° step.
    static func apply(_ turntable: inout TurntableComponent, to entity: Entity) {
        entity.orientation = simd_quatf(angle: turntable.angle, axis: [0, 1, 0])
        let detent = Int((turntable.angle / TurntableComponent.detent).rounded(.down))
        if detent != turntable.lastDetent {
            turntable.lastDetent = detent
            if let grip = entity.parent?.findEntity(named: gripName) {
                SoundEffects.play(.tick, on: grip, gain: -28, pitchVariation: 0.02)
            }
        }
    }

    static let gripName = "TurntableGrip"
}

/// The set's turntable rim, built to the base's size so its markings stay a readable size on
/// any base:
///
/// - The grip (turns with the base): a knurled brass band around the plinth, a maple lip just
///   above the base's surface with a tick every 15° and the angles written at the quarters, and
///   a generous invisible grab zone over the whole edge. Pinch anywhere on it and drag to spin.
/// - A fixed dark bezel just outside it, and, on the side facing the viewer, a cyan pointer and
///   a curved arrow either side: the same markings as the Pose Studio's stage.
///
/// While the base is being spun the band and lip brighten, so it's clear the rim took the grab.
@MainActor
final class TurntableRim {
    /// Turns with the base. Carries the grab zone.
    let grip = ModelEntity()
    /// Fixed around the base.
    let bezel = Entity()
    /// Fixed, on the side facing the viewer: the pointer and arrows, and where the angle readout floats.
    let marks = Entity()
    let readoutAnchor = Entity()

    private var band: ModelEntity?
    private var lip: ModelEntity?
    private var builtFor: (radius: Float, height: Float)?
    private(set) var isActive = false

    init() {
        grip.name = Turntable.gripName
        grip.components.set(TurntableGripComponent())
        grip.components.set(InputTargetComponent())
        grip.components.set(HoverEffectComponent(.highlight(.init(color: .white, strength: 0.6))))
        bezel.name = "TurntableBezel"
        marks.name = "TurntableMarks"
        readoutAnchor.name = "TurntableReadout"
        readoutAnchor.components.set(BillboardComponent())
        marks.addChild(readoutAnchor)
    }

    /// Rebuilds the rim for a base of `radius` whose surface is `height` above the table.
    func build(radius r: Float, height h: Float) {
        if let builtFor, abs(builtFor.radius - r) < 0.0005, abs(builtFor.height - h) < 0.0005 { return }
        builtFor = (r, h)
        for entity in [grip, bezel, marks] {
            for child in entity.children where child !== readoutAnchor { child.removeFromParent() }
        }

        func add(_ builder: MeshBuilder, _ name: String, _ material: any RealityKit.Material, to parent: Entity) -> ModelEntity? {
            guard let entity = builder.makeEntity(named: name, material: material) else { return nil }
            parent.addChild(entity)
            return entity
        }

        // Knurled band around the plinth: ridges you'd put your fingers on.
        let bandBottom = h * 0.3, bandTop = h * 0.82
        var band = MeshBuilder()
        band.addFrustum(bottomRadius: r + 0.0015, topRadius: r + 0.0015, bottomY: bandBottom, topY: bandTop, capTop: false)
        let ridges = 96
        for index in 0..<ridges {
            let angle = Float(index) / Float(ridges) * 2 * .pi
            band.addBox(center: RotationDial.point(angle, radius: r + 0.0026, y: (bandBottom + bandTop) / 2),
                        size: [0.0024, bandTop - bandBottom, 0.0022], yaw: angle)
        }
        self.band = add(band, "TurntableBand", LowPoly.material(RotationDial.brass, .metal), to: grip)

        // The lip: a maple ring just above the surface, where the markings are.
        let lipTop = h + 0.0025
        var lip = MeshBuilder()
        lip.addRing(innerRadius: r - 0.003, outerRadius: r + 0.02, y: lipTop, segments: 160)
        lip.addFrustum(bottomRadius: r + 0.02, topRadius: r + 0.02, bottomY: h - 0.004, topY: lipTop, segments: 160, capTop: false)
        self.lip = add(lip, "TurntableLip", LowPoly.material(RotationDial.maple, .satin), to: grip)
        _ = add(RotationDial.ticks(outerRadius: r + 0.018, y: lipTop, minor: 0.004, major: 0.0075, width: 0.0012,
                                   skippingLabels: r + 0.0085),
                "TurntableTicks", UnlitMaterial(color: RotationDial.walnutInk), to: grip)
        grip.addChild(RotationDial.labels(radius: r + 0.0085, y: lipTop, size: 0.0095,
                                          color: RotationDial.walnutInk, frontColor: RotationDial.walnutInk))

        // The grab zone: the whole edge, from the table to just above the lip.
        let segments = 32
        let zoneRadius = r + 0.006
        let chord = 2 * .pi * zoneRadius / Float(segments) * 1.15
        let zoneHeight = h + 0.012
        grip.components.set(CollisionComponent(shapes: (0..<segments).map { index in
            let angle = Float(index) / Float(segments) * 2 * .pi
            return ShapeResource.generateBox(size: [chord, zoneHeight, 0.05])
                .offsetBy(rotation: simd_quatf(angle: angle, axis: [0, 1, 0]),
                          translation: RotationDial.point(angle, radius: zoneRadius, y: zoneHeight / 2))
        }))

        // The fixed bezel, a little apart from the lip so it's clear which part turns.
        var ring = MeshBuilder()
        ring.addRing(innerRadius: r + 0.022, outerRadius: r + 0.031, y: h - 0.001, segments: 160)
        ring.addFrustum(bottomRadius: r + 0.031, topRadius: r + 0.031, bottomY: h - 0.007, topY: h - 0.001, segments: 160, capTop: false)
        _ = add(ring, "TurntableBezelRing", LowPoly.material(RotationDial.bezel, .metal), to: bezel)

        // Pointer over the lip, and arrows along the bezel either side of it.
        _ = add(RotationDial.pointerMesh(tip: r + 0.011, length: 0.017, width: 0.012, y: lipTop + 0.001),
                "TurntablePointer", UnlitMaterial(color: RotationDial.pointer), to: marks)
        _ = add(RotationDial.arrows(radius: r + 0.0265, y: h - 0.001, width: 0.0028, from: 0.032 / r, sweep: 0.11 / r),
                "TurntableArrows", UnlitMaterial(color: RotationDial.maple), to: marks)
        readoutAnchor.position = [0, lipTop + 0.03, r + 0.03]

        setActive(isActive)
    }

    /// Brightens the band and lip while the base is being spun.
    func setActive(_ active: Bool) {
        isActive = active
        band?.model?.materials = [LowPoly.material(active ? RotationDial.brassBright : RotationDial.brass, .metal)]
        lip?.model?.materials = [LowPoly.material(active ? UIColor(red: 0.95, green: 0.92, blue: 0.85, alpha: 1)
                                                         : RotationDial.maple, .satin)]
    }
}

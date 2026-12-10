//
//  ShotCameraRig.swift
//  Storyboard3DWorkspace
//

import RealityKit
import UIKit

/// Marks the shot camera's grab target, so its manipulation events are told apart from the
/// set's objects.
struct ShotCameraGripComponent: Component {}

/// Marks the framing guide's outline, which aims the camera: drag it and the camera pans
/// and tilts to follow, keeping the horizon level.
struct ShotCameraAimGripComponent: Component {}

/// Keeps the shot camera's model where its set-space pose says, as the base is moved or
/// spun. While it's in the person's hand, the hand decides and the ground marker follows.
struct ShotCameraRigComponent: Component {
    /// The set's space (`WorkspaceScene.objectsContainer`).
    var setSpace: Entity
    /// The camera's pose in the set's space.
    var pose: Transform
    var isHeld = false
    var rig: ShotCameraRig
}

struct ShotCameraRigSystem: System {
    private static let query = EntityQuery(where: .has(ShotCameraRigComponent.self))

    init(scene: Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard let state = entity.components[ShotCameraRigComponent.self], entity.isEnabled else { continue }
            state.rig.follow(setSpace: state.setSpace, pose: state.pose, isHeld: state.isHeld)
        }
    }
}

/// The shot camera in the room: a small cine camera with a clear lens, a faint frustum showing
/// what it frames, and a line down to the set showing its height. Only shown while composing.
///
/// It lives outside the staged set (under the workspace root), so it's never part of a photo,
/// never counted in the set's bounds, and never something objects can land on or be moved by.
final class ShotCameraRig {
    let root = Entity()
    /// The camera body, posed exactly where the shot camera is (the lens at its origin,
    /// looking down -Z). Grabbing it moves the camera; it never turns in the hand.
    let camera = Entity()
    /// The framing guide in front of the lens. Its outline is the aim grip: dragging it pans
    /// and tilts the camera. It's a sibling of `camera` (kept on the same pose), not a child,
    /// so its pinches never start the body's move gesture.
    let frustum = Entity()
    /// Floating status (shot name, lens, the developing spinner) sits here, above the body.
    let labelAnchor = Entity()
    private let model = Entity()
    private let flash = ModelEntity()
    private let tally = ModelEntity()
    /// A thin line from the camera straight down to the set, and a ring where it lands.
    private let groundMarker = Entity()
    private let dropLine = ModelEntity()
    private let footRing = ModelEntity()

    /// How far in front of the lens the framing guide is drawn.
    static let frameDistance: Float = 0.14
    /// The grab target is much larger than the body, so it's easy to pinch.
    static let gripSize: SIMD3<Float> = [0.085, 0.07, 0.085]

    private var builtFrame: (lens: CaptureLens, format: FrameFormat)?

    init() {
        root.name = "ShotCameraRig"
        camera.name = "ShotCamera"
        root.addChild(camera)
        camera.addChild(model)
        root.addChild(frustum)
        frustum.name = "ShotCameraFrame"
        frustum.components.set(ShotCameraAimGripComponent())
        frustum.components.set(InputTargetComponent())
        frustum.components.set(InteractionStyle.hover)
        camera.addChild(labelAnchor)
        labelAnchor.position = [0, 0.05, 0.03]
        labelAnchor.components.set(BillboardComponent())
        buildModel()
        flash.components.set(OpacityComponent(opacity: 0))
        frustum.addChild(flash)

        groundMarker.name = "ShotCameraGround"
        root.addChild(groundMarker)
        dropLine.model = ModelComponent(mesh: .generateBox(size: [0.0012, 1, 0.0012]),
                                        materials: [InteractionStyle.unlit(.white, opacity: 0.35)])
        groundMarker.addChild(dropLine)
        var ring = MeshBuilder()
        ring.addRing(innerRadius: 0.010, outerRadius: 0.0135, segments: 40)
        if let mesh = ring.makeMesh(named: "ShotCameraFoot") {
            footRing.model = ModelComponent(mesh: mesh, materials: [InteractionStyle.unlit(InteractionStyle.selection, opacity: 0.6)])
        }
        groundMarker.addChild(footRing)

        // Grabbing moves the camera. It never turns or resizes in the hand (a twisting wrist would
        // roll the horizon): aiming is done by dragging the framing guide, or with the panel.
        let shape = ShapeResource.generateBox(size: Self.gripSize).offsetBy(translation: [0, 0, 0.022])
        ManipulationComponent.configureEntity(camera, hoverEffect: .spotlight(.default), allowedInputTypes: .all,
                                              collisionShapes: [shape])
        if var manipulation = camera.components[ManipulationComponent.self] {
            manipulation.releaseBehavior = .stay
            manipulation.dynamics.primaryRotationBehavior = .none
            manipulation.dynamics.secondaryRotationBehavior = .none
            manipulation.dynamics.scalingBehavior = .none
            manipulation.dynamics.inertia = .zero
            camera.components.set(manipulation)
        }
        camera.components.set(ShotCameraGripComponent())
        root.isEnabled = false
    }

    // MARK: Placement

    /// Starts following a set-space pose (and keeps following as the base moves or spins).
    func attach(to setSpace: Entity) {
        let pose = root.components[ShotCameraRigComponent.self]?.pose ?? Transform()
        root.components.set(ShotCameraRigComponent(setSpace: setSpace, pose: pose, rig: self))
    }

    func setPose(_ shot: ShotCamera) {
        guard var state = root.components[ShotCameraRigComponent.self] else { return }
        state.pose = Transform(scale: .one, rotation: shot.orientation, translation: shot.position)
        root.components.set(state)
        if !state.isHeld { follow(setSpace: state.setSpace, pose: state.pose, isHeld: false) }
        if builtFrame.map({ $0.lens != shot.lens || $0.format != shot.format }) ?? true {
            buildFrame(lens: shot.lens, format: shot.format)
        }
    }

    func setHeld(_ isHeld: Bool) {
        guard var state = root.components[ShotCameraRigComponent.self] else { return }
        state.isHeld = isHeld
        root.components.set(state)
        showInHand(isHeld)
    }

    /// Lights the tally in the selection color while the camera is moved or aimed by hand.
    func showInHand(_ inHand: Bool) {
        tally.model?.materials = [LowPoly.material(inHand ? InteractionStyle.selection : Self.tallyColor, .glow)]
    }

    func setVisible(_ isVisible: Bool) {
        root.isEnabled = isVisible
    }

    var isVisible: Bool { root.isEnabled }

    /// Where the camera body is now, in the set's space (while it's being dragged, this is
    /// where the hand has it).
    func cameraPositionInSet() -> SIMD3<Float>? {
        guard let state = root.components[ShotCameraRigComponent.self] else { return nil }
        return camera.position(relativeTo: state.setSpace)
    }

    /// A point in the room (scene space), in the set's space.
    func setSpacePoint(fromScene point: SIMD3<Float>) -> SIMD3<Float>? {
        guard let state = root.components[ShotCameraRigComponent.self] else { return nil }
        return state.setSpace.convert(position: point, from: nil)
    }

    fileprivate func follow(setSpace: Entity, pose: Transform, isHeld: Bool) {
        let setToWorld = setSpace.transformMatrix(relativeTo: nil)
        if !isHeld {
            camera.setTransformMatrix(setToWorld * pose.matrix, relativeTo: nil)
        }
        // The ground marker stands under the camera in the set's space, upright.
        let local = isHeld ? camera.position(relativeTo: setSpace) : pose.translation
        let height = max(local.y, 0)
        groundMarker.setTransformMatrix(setToWorld * Transform(translation: [local.x, 0, local.z]).matrix, relativeTo: nil)
        dropLine.isEnabled = height > 0.004
        dropLine.scale = [1, max(height - 0.012, 0.001), 1]
        dropLine.position = [0, height / 2 - 0.006, 0]
        footRing.isEnabled = local.y > -0.002
        // The framing guide rides with the body (they share a parent).
        frustum.transform = camera.transform
    }

    // MARK: Feedback

    /// A quick white blink across the framing guide when the shutter fires.
    func flashShutter() {
        guard SceneFeedback.isEnabled else { return }
        let fade = FromToByAnimation<Float>(from: 0.7, to: 0, duration: 0.4, timing: .easeOut, bindTarget: .opacity)
        if let animation = try? AnimationResource.generate(with: fade) {
            flash.playAnimation(animation)
        }
    }

    /// The photo just taken appears in the camera's frame, then shrinks back into the camera,
    /// as if it's been filed.
    func showPhoto(_ image: CGImage) {
        guard SceneFeedback.isEnabled, root.isEnabled,
              let texture = try? TextureResource(image: image, options: .init(semantic: .color)) else { return }
        let half = Self.frameHalfSize(lens: builtFrame?.lens ?? .standard)
        var material = UnlitMaterial()
        material.color = .init(texture: .init(texture))
        let card = ModelEntity(mesh: .generatePlane(width: half.x * 2, height: half.y * 2, cornerRadius: half.y * 0.04),
                               materials: [material])
        card.position = [0, 0, -Self.frameDistance + 0.001]
        camera.addChild(card)
        var landed = card.transform
        landed.scale = SIMD3(repeating: 0.12)
        landed.translation = [0, 0.02, 0.02]
        let fade = FromToByAnimation<Float>(from: 1, to: 0, duration: 0.25, timing: .easeIn,
                                            bindTarget: .opacity, fillMode: .forwards, delay: 0.5)
        Task { @MainActor [weak card] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let card else { return }
            card.move(to: landed, relativeTo: card.parent, duration: 0.55, timingFunction: .easeIn)
            if let animation = try? AnimationResource.generate(with: fade) { card.playAnimation(animation) }
            try? await Task.sleep(for: .milliseconds(800))
            card.removeFromParent()
        }
    }

    // MARK: Building

    private static let bodyColor = UIColor(red: 0.16, green: 0.17, blue: 0.19, alpha: 1)
    private static let trimColor = UIColor(red: 0.74, green: 0.6, blue: 0.38, alpha: 1)
    private static let tallyColor = UIColor(red: 1, green: 0.27, blue: 0.22, alpha: 1)

    /// A compact cine camera: a body behind a lens barrel with a brass ring, a top handle, a
    /// side eyepiece, and a red tally light. The glass glows faintly cyan so the lens direction
    /// reads at a glance.
    private func buildModel() {
        let body = LowPoly.box([0.044, 0.032, 0.034], Self.bodyColor, at: [0, 0, 0.035], cornerRadius: 0.005, finish: .satin)
        model.addChild(body)

        let barrel = LowPoly.cylinder(height: 0.02, radius: 0.0115, Self.bodyColor, at: [0, 0, 0.009], finish: .satin)
        barrel.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        model.addChild(barrel)
        let ring = LowPoly.cylinder(height: 0.004, radius: 0.0132, Self.trimColor, at: [0, 0, 0.0025], finish: .metal)
        ring.orientation = barrel.orientation
        model.addChild(ring)
        let glass = ModelEntity(mesh: .generateCylinder(height: 0.001, radius: 0.0092),
                                materials: [LowPoly.material(UIColor(red: 0.32, green: 0.72, blue: 0.95, alpha: 1), .glow)])
        glass.orientation = barrel.orientation
        glass.position = [0, 0, -0.0012]
        model.addChild(glass)

        let handle = LowPoly.box([0.006, 0.006, 0.026], Self.trimColor, at: [0, 0.022, 0.034], cornerRadius: 0.002, finish: .metal)
        model.addChild(handle)
        for z: Float in [0.024, 0.044] {
            model.addChild(LowPoly.box([0.004, 0.006, 0.004], Self.trimColor, at: [0, 0.018, z], finish: .metal))
        }
        let eyepiece = LowPoly.box([0.008, 0.012, 0.014], Self.bodyColor, at: [-0.024, 0.006, 0.048], cornerRadius: 0.003)
        model.addChild(eyepiece)

        tally.model = ModelComponent(mesh: .generateSphere(radius: 0.0024), materials: [LowPoly.material(Self.tallyColor, .glow)])
        tally.position = [0.015, 0.0175, 0.019]
        model.addChild(tally)
    }

    /// Half the framing guide's width and height (the full 16:9 frame) at `frameDistance`.
    static func frameHalfSize(lens: CaptureLens) -> SIMD2<Float> {
        [frameDistance * tan(lens.horizontalFOV / 2), frameDistance * tan(lens.verticalFOV / 2)]
    }

    /// The framing guide: faint lines from the lens to the picture's corners, the picture's
    /// outline (inside any letterbox or pillarbox bars), and bolder corner marks.
    private func buildFrame(lens: CaptureLens, format: FrameFormat) {
        builtFrame = (lens, format)
        frustum.children.removeAll()
        frustum.addChild(flash)
        let distance = Self.frameDistance
        let half = Self.frameHalfSize(lens: lens)
        let picture = SIMD2(half.x * (1 - 2 * format.pillarFraction), half.y * (1 - 2 * format.matteFraction))

        let outline = InteractionStyle.unlit(.white, opacity: 0.6)
        let edge = InteractionStyle.unlit(InteractionStyle.selection, opacity: 0.28)
        let corner = InteractionStyle.unlit(.white, opacity: 0.95)
        let line: Float = 0.0008

        func bar(_ size: SIMD2<Float>, at position: SIMD2<Float>, _ material: UnlitMaterial) {
            let entity = ModelEntity(mesh: .generatePlane(width: size.x, height: size.y), materials: [material])
            entity.position = [position.x, position.y, -distance]
            frustum.addChild(entity)
        }
        bar([picture.x * 2 + line, line], at: [0, picture.y], outline)
        bar([picture.x * 2 + line, line], at: [0, -picture.y], outline)
        bar([line, picture.y * 2 + line], at: [-picture.x, 0], outline)
        bar([line, picture.y * 2 + line], at: [picture.x, 0], outline)
        let reach = min(picture.x, picture.y) * 0.3
        let thick: Float = 0.0018
        for sx: Float in [-1, 1] {
            for sy: Float in [-1, 1] {
                bar([reach, thick], at: [sx * (picture.x - reach / 2), sy * picture.y], corner)
                bar([thick, reach], at: [sx * picture.x, sy * (picture.y - reach / 2)], corner)
            }
        }
        // A small cross at the center of the frame.
        let arm = picture.y * 0.12
        bar([arm, line * 1.5], at: [0, 0], outline)
        bar([line * 1.5, arm], at: [0, 0], outline)

        // Lines from the lens out to each corner of the picture.
        for sx: Float in [-1, 1] {
            for sy: Float in [-1, 1] {
                let end = SIMD3(sx * picture.x, sy * picture.y, -distance)
                let length = simd_length(end)
                let strut = ModelEntity(mesh: .generateBox(size: [line, line, length]), materials: [edge])
                strut.position = end / 2
                strut.orientation = simd_quatf(from: [0, 0, -1], to: end / length)
                frustum.addChild(strut)
            }
        }

        flash.model = ModelComponent(mesh: .generatePlane(width: picture.x * 2, height: picture.y * 2),
                                     materials: [UnlitMaterial(color: .white)])
        flash.position = [0, 0, -distance + 0.0005]

        // The aim grip: bands along the outline, generous enough to pinch, with the middle left
        // open so objects seen through the frame can still be grabbed.
        let band = Self.aimGripBand
        let frameZ = -distance
        func strip(_ size: SIMD2<Float>, at position: SIMD2<Float>) -> ShapeResource {
            ShapeResource.generateBox(size: [size.x, size.y, 0.01]).offsetBy(translation: [position.x, position.y, frameZ])
        }
        frustum.components.set(CollisionComponent(shapes: [
            strip([picture.x * 2 + band, band], at: [0, picture.y]),
            strip([picture.x * 2 + band, band], at: [0, -picture.y]),
            strip([band, picture.y * 2], at: [-picture.x, 0]),
            strip([band, picture.y * 2], at: [picture.x, 0]),
        ]))
    }

    /// How wide the frame's pinchable outline is.
    static let aimGripBand: Float = 0.014
}

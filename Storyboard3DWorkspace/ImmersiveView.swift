//
//  ImmersiveView.swift
//  Storyboard3DWorkspace
//
//  Created by Preston Thoman on 11/4/26.
//

import SwiftUI
import RealityKit

struct ImmersiveView: View {

    @Environment(AppModel.self) private var appModel
    /// The locked object a pinch is trying to drag, so the lock is only pointed at once per try.
    @State private var lockedDragTarget: Entity?

    private static let countdownAttachmentID = "countdown"
    private static let framingAttachmentID = "framing"
    private static let toolbarAttachmentID = "objectToolbar"
    private static let rimReadoutAttachmentID = "rimReadout"
    private static let poseMatchAttachmentID = "poseMatch"
    private static let cameraControlsAttachmentID = "cameraControls"

    var body: some View {
        RealityView { content, attachments in
            let workspace = appModel.workspace
            // These may still be parented to a previous session's content.
            workspace.root.removeFromParent()
            workspace.viewfinder.removeFromParent()
            workspace.earpiece.removeFromParent()
            content.add(workspace.root)
            content.add(workspace.viewfinder)
            content.add(workspace.earpiece)

            // The self-timer count floats in the middle of the viewfinder.
            if let countdown = attachments.entity(for: Self.countdownAttachmentID) {
                countdown.position = [0, 0, -WorkspaceScene.viewfinderDistance]
                workspace.viewfinder.addChild(countdown)
            }
            // Lens, format, and lighting sit just under the frame, like a camera's status line.
            if let framing = attachments.entity(for: Self.framingAttachmentID) {
                workspace.viewfinder.addChild(framing)
            }
            // The shutter and camera settings ride on the viewfinder, under the frame, so the
            // whole camera moves as one.
            if let controls = attachments.entity(for: Self.cameraControlsAttachmentID) {
                workspace.viewfinder.addChild(controls)
            }
            // Edits for the selected object float just above it.
            if let toolbar = attachments.entity(for: Self.toolbarAttachmentID) {
                workspace.handles.toolbarAnchor.addChild(toolbar)
            }
            // The base's angle, over its pointer, while it turns (and a hint until it first does).
            if let readout = attachments.entity(for: Self.rimReadoutAttachmentID) {
                workspace.rim.readoutAnchor.addChild(readout)
            }
            // The demo's pose match, over the target outline.
            if let readout = attachments.entity(for: Self.poseMatchAttachmentID) {
                workspace.poseTargetLabelAnchor.addChild(readout)
            }

            workspace.subscriptions = [
                content.subscribe(to: ManipulationEvents.WillBegin.self) { event in
                    workspace.setHeld(true, for: event.entity)
                    if let object = workspace.object(containing: event.entity) {
                        SoundEffects.play(.grab, on: object, gain: -14)
                    }
                    appModel.manipulationBegan(on: event.entity)
                },
                // Moving previews any alignment; it never changes the object's rotation.
                content.subscribe(to: ManipulationEvents.DidUpdateTransform.self) { event in
                    appModel.manipulationUpdated(on: event.entity)
                },
                // Letting go hands the object to gravity.
                content.subscribe(to: ManipulationEvents.WillRelease.self) { event in
                    workspace.setHeld(false, for: event.entity)
                    appModel.manipulationReleased(on: event.entity)
                },
                content.subscribe(to: ManipulationEvents.WillEnd.self) { event in
                    workspace.setHeld(false, for: event.entity)
                    appModel.manipulationEnded(on: event.entity)
                    // Auto-save the new arrangement into the selected keyframe once it settles.
                    appModel.sceneEdited()
                }
            ]
        } update: { _, attachments in
            appModel.workspace.setViewfinderVisible(appModel.isViewfinderVisible)
            updateLabels(attachments)
            // The demo's target outline replaces the onion skin on the shot it's shown for.
            let poseTarget = appModel.demoPoseTarget
            appModel.workspace.setPoseTarget(poseTarget)
            appModel.workspace.setOnionSkin(poseTarget == nil ? appModel.onionSkinPoses : nil,
                                            characterPoses: poseTarget == nil ? appModel.onionSkinCharacterPoses : [:])
            if let framing = attachments.entity(for: Self.framingAttachmentID) {
                let half = WorkspaceScene.viewfinderHalfSize(for: appModel.captureLens)
                framing.position = [0, -half.y - 0.014, -WorkspaceScene.viewfinderDistance]
            }
            if let controls = attachments.entity(for: Self.cameraControlsAttachmentID) {
                let half = WorkspaceScene.viewfinderHalfSize(for: appModel.captureLens)
                controls.position = [0, -half.y - 0.06, -WorkspaceScene.viewfinderDistance]
            }
        } attachments: {
            Attachment(id: Self.countdownAttachmentID) {
                CountdownBadge()
            }
            Attachment(id: Self.framingAttachmentID) {
                FramingLabel()
            }
            Attachment(id: Self.cameraControlsAttachmentID) {
                ViewfinderControls()
            }
            Attachment(id: Self.toolbarAttachmentID) {
                ObjectToolbar()
            }
            Attachment(id: Self.rimReadoutAttachmentID) {
                TurntableReadout()
            }
            Attachment(id: Self.poseMatchAttachmentID) {
                PoseMatchReadout()
            }
            ForEach(appModel.objects) { object in
                Attachment(id: object.id) {
                    ObjectNameTag(name: object.name, isLocked: appModel.isProtected(object.id))
                }
            }
        }
        // The base's edge: swipe to spin the whole set like a turntable.
        .gesture(
            DragGesture(minimumDistance: 0)
                .targetedToEntity(where: .has(TurntableGripComponent.self))
                .onChanged { value in
                    appModel.dragTurntable(to: value.convert(value.location3D, from: .local, to: .scene))
                }
                .onEnded { _ in appModel.endTurntableDrag() }
        )
        // A locked object can't be grabbed: trying selects it and points at its lock.
        .gesture(
            DragGesture(minimumDistance: 8)
                .targetedToEntity(where: .has(LockedObjectComponent.self))
                .onChanged { value in
                    if lockedDragTarget !== value.entity {
                        lockedDragTarget = value.entity
                        appModel.protectedObjectTouched(value.entity)
                    }
                }
                .onEnded { _ in lockedDragTarget = nil }
        )
        // The base's handle: slide the whole set along the table (or anywhere, when floating).
        .gesture(
            DragGesture(minimumDistance: 0)
                .targetedToEntity(where: .has(BaseMoveGripComponent.self))
                .onChanged { value in
                    appModel.dragBase(to: value.convert(value.location3D, from: .local, to: .scene))
                }
                .onEnded { _ in appModel.endBaseDrag() }
        )
        // Selection handles: turn or resize the selected object.
        .gesture(
            DragGesture(minimumDistance: 0)
                .targetedToEntity(where: .has(SelectionHandleComponent.self))
                .onChanged { value in
                    appModel.dragHandle(value.entity, to: value.convert(value.location3D, from: .local, to: .scene))
                }
                .onEnded { _ in appModel.endHandleDrag() }
        )
        // Taps on objects are read from their pinches (see `ObjectTapArbiter`). This gesture is
        // a fallback for taps that don't start one; simultaneous, so the system's grab on each
        // object can't block it.
        .simultaneousGesture(
            SpatialTapGesture()
                .targetedToAnyEntity()
                .onEnded { value in appModel.objectTapped(value.entity) }
        )
        .onChange(of: appModel.isViewfinderVisible) { _, isVisible in
            appModel.viewfinderVisibilityChanged(isVisible)
        }
        .task {
            await appModel.workspaceDidOpen()
        }
        .onDisappear {
            appModel.workspaceDidClose()
            appModel.workspace.subscriptions.removeAll()
        }
    }
}

extension ImmersiveView {
    /// Hands each name tag its object and says whether it should show.
    private func updateLabels(_ attachments: RealityViewAttachments) {
        let workspace = appModel.workspace
        for object in appModel.objects {
            guard let tag = attachments.entity(for: object.id) else { continue }
            if tag.parent !== workspace.labelsRoot {
                workspace.labelsRoot.addChild(tag)
                tag.components.set(BillboardComponent())
            }
            tag.components.set(ObjectLabelComponent(
                target: workspace.object(withID: object.id),
                wantsVisible: appModel.showsObjectLabels && object.id != appModel.selectedObjectID
            ))
        }
    }
}

private struct CountdownBadge: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        ZStack {
            if let remaining = appModel.captureCountdown {
                Text("\(remaining)")
                    .font(.system(size: 56, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .frame(width: 96, height: 96)
                    .glassBackgroundEffect(in: Circle())
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else if appModel.isCapturing {
                // After "1": the photo is rendering (several seconds with lens blur).
                VStack(spacing: 6) {
                    ProgressView()
                    Text("Developing…")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                }
                .frame(width: 112, height: 96)
                .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 24))
                .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: appModel.captureCountdown)
        .animation(.easeInOut(duration: 0.2), value: appModel.isCapturing)
    }
}

/// Over the base's pointer: the angle while the base turns, and until it's first turned, a
/// quiet hint that the rim spins it.
private struct TurntableReadout: View {
    @Environment(AppModel.self) private var appModel
    /// The angle is showing: from the first touch until shortly after the base comes to rest.
    @State private var showsAngle = false
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            if showsAngle {
                TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
                    Text("\(Int(appModel.workspace.baseDialDegrees))°")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .glassBackgroundEffect(in: Capsule())
                }
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
            } else if !appModel.hasSpunBase && appModel.immersiveSpaceState == .open {
                Label("Pinch the rim and drag to spin", systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassBackgroundEffect(in: Capsule())
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showsAngle)
        .animation(.easeInOut(duration: 0.3), value: appModel.hasSpunBase)
        .allowsHitTesting(false)
        .onChange(of: appModel.baseTurnedAt) { _, turned in
            guard turned != nil else { return }
            showsAngle = true
            hideTask?.cancel()
            hideTask = Task {
                // Wait for it to stop (it may coast after a flick), then a moment longer.
                repeat {
                    try? await Task.sleep(for: .milliseconds(300))
                    if Task.isCancelled { return }
                } while appModel.workspace.isBaseTurning
                try? await Task.sleep(for: .seconds(1.2))
                if !Task.isCancelled { showsAngle = false }
            }
        }
    }
}

/// "35 mm · 2.39:1 · Golden Hour" under the viewfinder.
/// Under the viewfinder: lighting, camera settings, and the shutter, so a photo can be set
/// up and taken without looking away from the frame.
private struct ViewfinderControls: View {
    var body: some View {
        HStack(spacing: 14) {
            CaptureControls()
                .fixedSize()
            ShutterButton(size: 56)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassBackgroundEffect(in: Capsule())
    }
}

private struct FramingLabel: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "record.circle")
                .foregroundStyle(appModel.isCapturing ? .red : .white.opacity(0.7))
            Text([appModel.captureLens.label, appModel.captureLook.format.label, appModel.captureLighting.name]
                    .joined(separator: "  ·  "))
                .monospacedDigit()
        }
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.black.opacity(0.35), in: Capsule())
        .animation(.easeInOut(duration: 0.2), value: appModel.isCapturing)
    }
}

#Preview(immersionStyle: .mixed) {
    ImmersiveView()
        .environment(AppModel())
}

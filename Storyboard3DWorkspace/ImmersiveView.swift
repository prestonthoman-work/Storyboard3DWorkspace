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

    private static let shotCameraLabelAttachmentID = "shotCameraLabel"
    private static let toolbarAttachmentID = "objectToolbar"
    private static let rimReadoutAttachmentID = "rimReadout"

    var body: some View {
        RealityView { content, attachments in
            let workspace = appModel.workspace
            // These may still be parented to a previous session's content.
            workspace.root.removeFromParent()
            workspace.earpiece.removeFromParent()
            content.add(workspace.root)
            content.add(workspace.earpiece)

            // The shot camera's status (which shot, lens and frame, developing) floats above it.
            if let label = attachments.entity(for: Self.shotCameraLabelAttachmentID) {
                workspace.shotCameraRig.labelAnchor.addChild(label)
            }
            // Edits for the selected object float just above it.
            if let toolbar = attachments.entity(for: Self.toolbarAttachmentID) {
                workspace.handles.toolbarAnchor.addChild(toolbar)
            }
            // The base's angle, over its pointer, while it turns (and a hint until it first does).
            if let readout = attachments.entity(for: Self.rimReadoutAttachmentID) {
                workspace.rim.readoutAnchor.addChild(readout)
            }

            // The shot camera is grabbed with the same system gesture as objects, but it isn't one:
            // its events go to the camera, never to selection, snapping, gravity, or recoloring.
            @MainActor func isShotCamera(_ entity: Entity) -> Bool {
                entity.components.has(ShotCameraGripComponent.self)
            }
            workspace.subscriptions = [
                content.subscribe(to: ManipulationEvents.WillBegin.self) { event in
                    if isShotCamera(event.entity) { appModel.shotCameraGrabBegan(); return }
                    workspace.setHeld(true, for: event.entity)
                    if let object = workspace.object(containing: event.entity) {
                        SoundEffects.play(.grab, on: object, gain: -14)
                    }
                    appModel.manipulationBegan(on: event.entity)
                },
                // Moving previews any alignment; it never changes the object's rotation.
                content.subscribe(to: ManipulationEvents.DidUpdateTransform.self) { event in
                    if isShotCamera(event.entity) { appModel.shotCameraGrabMoved(); return }
                    appModel.manipulationUpdated(on: event.entity)
                },
                // Letting go hands the object to gravity.
                content.subscribe(to: ManipulationEvents.WillRelease.self) { event in
                    if isShotCamera(event.entity) { return }
                    workspace.setHeld(false, for: event.entity)
                    appModel.manipulationReleased(on: event.entity)
                },
                content.subscribe(to: ManipulationEvents.WillEnd.self) { event in
                    if isShotCamera(event.entity) { appModel.shotCameraGrabEnded(); return }
                    workspace.setHeld(false, for: event.entity)
                    appModel.manipulationEnded(on: event.entity)
                    // Auto-save the new arrangement into the selected keyframe once it settles.
                    appModel.sceneEdited()
                }
            ]
        } update: { _, attachments in
            appModel.workspace.shotCameraRig.setVisible(appModel.isShotCameraVisible)
            updateLabels(attachments)
            appModel.workspace.setOnionSkin(appModel.onionSkinPoses, characterPoses: appModel.onionSkinCharacterPoses)
        } attachments: {
            Attachment(id: Self.shotCameraLabelAttachmentID) {
                ShotCameraLabel()
            }
            Attachment(id: Self.toolbarAttachmentID) {
                ObjectToolbar()
            }
            Attachment(id: Self.rimReadoutAttachmentID) {
                TurntableReadout()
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
        // The shot camera's framing guide: drag its outline to pan and tilt the camera.
        .gesture(
            DragGesture(minimumDistance: 0)
                .targetedToEntity(where: .has(ShotCameraAimGripComponent.self))
                .onChanged { value in
                    appModel.dragShotAim(to: value.convert(value.location3D, from: .local, to: .scene))
                }
                .onEnded { _ in appModel.endShotAimDrag() }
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

/// Above the shot camera: which shot it's composing, its lens and frame, and the developing
/// spinner while a photo renders. Never in photos (the camera and its label aren't in the set).
private struct ShotCameraLabel: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        HStack(spacing: 6) {
            if appModel.isCapturing {
                ProgressView()
                    .controlSize(.mini)
                Text("Developing…")
            } else {
                Image(systemName: "video.fill")
                    .foregroundStyle(appModel.isShotChanged ? .orange : .white.opacity(0.8))
                Text([appModel.captureTarget.map { appModel.shotCode($0.keyframe.id) }, appModel.shotCamera.summary]
                        .compactMap { $0 }.joined(separator: "  ·  "))
                    .monospacedDigit()
            }
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .glassBackgroundEffect(in: Capsule())
        .animation(.easeInOut(duration: 0.2), value: appModel.isCapturing)
        .allowsHitTesting(false)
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

#Preview(immersionStyle: .mixed) {
    ImmersiveView()
        .environment(AppModel())
}

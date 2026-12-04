//
//  AppModel+Demo.swift
//  Storyboard3DWorkspace
//
//  The prepared demo's guided moments: the shots play once when the set is placed, one shot
//  is left for the viewer with a target pose to match, and once every shot has a photo the
//  finished storyboard is presented. None of it changes how the full tools work.
//

import Foundation
import RealityKit
import simd

extension AppModel {
    static func demoStageKey(_ projectID: UUID) -> String { "demoStage-\(projectID.uuidString)" }

    /// The open project is the prepared demo.
    var isDemoProject: Bool {
        guard let id = currentProject?.id else { return false }
        return UserDefaults.standard.string(forKey: Self.demoProjectKey) == id.uuidString
    }

    /// Reads where the open demo is (a new demo starts at the intro). Clears it for other projects.
    func refreshDemoStage() {
        demoIntroTask?.cancel()
        demoIntroTask = nil
        guard isDemoProject, let id = currentProject?.id else {
            demoStage = nil
            return
        }
        demoStage = UserDefaults.standard.string(forKey: Self.demoStageKey(id)).flatMap(DemoStage.init(rawValue:)) ?? .intro
    }

    func setDemoStage(_ stage: DemoStage) {
        guard demoStage != nil, let id = currentProject?.id else { return }
        demoStage = stage
        UserDefaults.standard.set(stage.rawValue, forKey: Self.demoStageKey(id))
    }

    // MARK: The viewer's shot

    /// The shot left for the viewer, and the character to pose in it.
    var demoYourShot: (spec: StarterScene.YourShot, keyframe: Keyframe, characterID: ObjectID)? {
        guard demoStage != nil, let spec = StarterScene.walkHome.yourShot else { return nil }
        let keyframes = animator.timeline.keyframes
        guard keyframes.indices.contains(spec.shot),
              let character = characters.first(where: { $0.name == spec.character }) else { return nil }
        return (spec, keyframes[spec.shot], character.id)
    }

    /// The storyboard marks this shot as the viewer's until the demo is finished.
    func isDemoYourShot(_ id: Keyframe.ID) -> Bool {
        demoStage != nil && demoStage != .finished && demoYourShot?.keyframe.id == id
    }

    /// The viewer's shot is showing in the set and waiting to be posed.
    var isPosingDemoShot: Bool {
        guard demoStage == .pose, !animator.isPlaying, let yours = demoYourShot else { return false }
        return animator.selectedKeyframeID == yours.keyframe.id
    }

    /// The outline to show in the set: where the character should stand, and its pose.
    var demoPoseTarget: (objectID: ObjectID, transform: Transform, pose: CharacterPose)? {
        guard immersiveSpaceState == .open, isPosingDemoShot, let yours = demoYourShot,
              let object = workspace.object(withID: yours.characterID) else { return nil }
        var transform = object.transform
        transform.translation = [yours.spec.target.x, object.position.y, yours.spec.target.z]
        transform.rotation = simd_quatf(angle: yours.spec.target.yawDegrees * .pi / 180, axis: [0, 1, 0])
        return (yours.characterID, transform, yours.spec.target.pose.pose)
    }

    /// How closely the character matches the target, from 0 to 1, while it's being posed.
    var demoPoseMatch: Double? {
        guard isPosingDemoShot, let yours = demoYourShot,
              let object = workspace.object(withID: yours.characterID) else { return nil }
        // Refresh with every pose change, undo, and redo.
        _ = poseEditor.revision
        _ = undoStack.count
        _ = redoStack.count
        guard let pose = poseEditor.pose(of: object) else { return nil }
        return Self.poseMatch(pose, yawDegrees: Self.yawDegrees(of: object.orientation),
                              to: yours.spec.target.pose.pose, yawDegrees: yours.spec.target.yawDegrees)
    }

    /// Close enough to snap onto the target.
    static let poseMatchThreshold = 0.85

    /// 1 for an exact match, falling to 0 as the body's joints (and the way it faces) differ.
    /// The torso, hips, knees, and shoulders count double; the head is left out, since it may
    /// be turned to look at someone; and hand shapes don't count.
    static func poseMatch(_ pose: CharacterPose, yawDegrees: Float,
                          to target: CharacterPose, yawDegrees targetYaw: Float) -> Double {
        let ignored: Set<Joint> = [.head, .neck]
        let major: Set<Joint> = [.spine, .chest, .leftHip, .rightHip, .leftKnee, .rightKnee, .leftShoulder, .rightShoulder]
        var weighted: Float = 0
        var weights: Float = 0
        for joint in Joint.allCases where !ignored.contains(joint) {
            let a = pose[joint], b = target[joint]
            // Joints that are straight in both poses say nothing about the match.
            guard !(a.isZero && b.isZero) else { continue }
            let difference = SIMD3(a.bend - b.bend, a.twist - b.twist, a.side - b.side)
            let weight: Float = major.contains(joint) ? 2 : 1
            weighted += min(simd_length(difference), 90) * weight
            weights += weight
        }
        let jointError = weights > 0 ? weighted / weights : 0
        var facing = abs(yawDegrees - targetYaw).truncatingRemainder(dividingBy: 360)
        if facing > 180 { facing = 360 - facing }
        let error = 0.8 * jointError + 0.2 * min(facing, 90)
        return Double(max(0, 1 - error / 60))
    }

    /// Which way an upright object faces, in degrees.
    static func yawDegrees(of rotation: simd_quatf) -> Float {
        2 * atan2(rotation.imag.y, rotation.real) * 180 / .pi
    }

    /// Called after a pose edit: if the character is close enough, it eases onto the exact
    /// target, and the shot moves on to its photo. Never while the character is locked.
    func checkDemoPoseMatch() {
        guard let match = demoPoseMatch, match >= Self.poseMatchThreshold, let yours = demoYourShot,
              !isProtected(yours.characterID), let object = workspace.object(withID: yours.characterID) else { return }
        let target = yours.spec.target
        object.position = [target.x, object.position.y, target.z]
        object.orientation = simd_quatf(angle: target.yawDegrees * .pi / 180, axis: [0, 1, 0])
        poseEditor.setPose(target.pose.pose, on: object)
        ObjectGravitySystem.keepAboveSurface(object)
        for child in SceneFeedback.content(of: object) {
            SceneFeedback.spring(child, from: SIMD3(repeating: 0.85), stiffness: 300, damping: 14)
        }
        SoundEffects.play(.land, on: object, gain: -6)
        workspace.dismissPoseTarget()
        exports.invalidate()
        setDemoStage(.photo)
    }

    // MARK: Intro

    /// The set is in place in the room. The first time, the shots play for the viewer;
    /// after that, any ready-made photos still missing are rendered.
    func demoSetIsReady() {
        guard let stage = demoStage, demoIntroTask == nil, immersiveSpaceState == .open, isBaseReady else { return }
        if stage == .intro {
            playDemoIntro()
        } else {
            Task { await prepareDemoPhotos() }
        }
    }

    /// Plays every shot once from the start, then fills in the ready-made photos and shows
    /// the viewer's shot. Watch Again runs it any time in the demo.
    func playDemoIntro() {
        guard demoStage != nil, animator.timeline.canPlay, let first = animator.timeline.keyframes.first else { return }
        demoIntroTask?.cancel()
        finishTakingPhoto()
        selectKeyframe(first)
        animator.play()
        demoIntroTask = Task { [weak self] in
            while self?.animator.isPlaying == true {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
            }
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            if let yours = self.demoYourShot, self.demoStage != .finished {
                self.selectKeyframe(yours.keyframe)
            }
            if self.demoStage == .intro { self.setDemoStage(.pose) }
            self.demoIntroTask = nil
            await self.prepareDemoPhotos()
        }
    }

    /// Renders the photos the demo comes with, for any of those shots still without one,
    /// from fixed angles around the base. Each lands on its shot as it's ready.
    func prepareDemoPhotos() async {
        guard demoStage != nil, !isPreparingDemoPhotos, let background else { return }
        let ids = animator.timeline.keyframes.map(\.id)
        let wanted = StarterScene.walkHome.photoAngles
            .filter { ids.indices.contains($0.key) && photos.primaryPhoto(for: ids[$0.key]) == nil }
            .sorted { $0.key < $1.key }
        guard !wanted.isEmpty else { return }
        isPreparingDemoPhotos = true
        defer { isPreparingDemoPhotos = false }

        for (index, angle) in wanted {
            guard let keyframe = animator.timeline.keyframe(ids[index]) else { continue }
            let timeline = animator.timeline
            let snapshot = workspace.snapshot(at: keyframe.poses, characterPoses: keyframe.characterPoses,
                                              keyframedObjects: timeline.keyframedObjectIDs,
                                              holds: timeline.heldProps(at: keyframe.time))
            let camera = workspace.baseCamera(eye: angle.eye, target: angle.target, lens: angle.lens)
            guard let image = try? await CompositionRenderer().render(
                    snapshot: snapshot, backdrop: workspace.backdrop, backdropPose: nil, background: background.image,
                    camera: camera, lighting: captureLighting, look: captureLook),
                  // The shot may have been deleted, or photographed, while this rendered.
                  animator.timeline.keyframe(keyframe.id) != nil, photos.primaryPhoto(for: keyframe.id) == nil,
                  let photo = photos.add(image, lens: angle.lens, keyframe: keyframe.id, camera: camera,
                                         lighting: captureLighting, look: captureLook)
            else { continue }
            photos.setPrimary(photo)
            photoLanding = PhotoLanding(keyframeID: keyframe.id, count: (photoLanding?.count ?? 0) + 1)
            exports.invalidate()
            documentChanged()
        }
    }

    // MARK: Finish

    /// After a photo is filed: once every shot has one, the demo is finished and the
    /// storyboard is presented, after a moment for the photo to land.
    func demoPhotoTaken() {
        guard let stage = demoStage, stage != .finished else { return }
        let keyframes = animator.timeline.keyframes
        guard !keyframes.isEmpty, keyframes.allSatisfy({ photos.primaryPhoto(for: $0.id) != nil }) else { return }
        setDemoStage(.finished)
        workspace.setPoseTarget(nil)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            self?.finishedFilmRequest += 1
        }
    }
}

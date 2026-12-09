//
//  AppModel+Demo.swift
//  Storyboard3DWorkspace
//
//  The prepared demo's guided moments: the shots play once when the set is placed, then a
//  short activity (add a shot of your own, make a character wave in it with one tap, and take
//  its photo), and once that photo is in, the finished storyboard is presented. None of it
//  changes how the full tools work.
//

import Foundation

extension AppModel {
    static func demoStageKey(_ projectID: UUID) -> String { "demoStage-\(projectID.uuidString)" }
    static func demoShotsKey(_ projectID: UUID) -> String { "demoShots-\(projectID.uuidString)" }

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
            demoShotIDs = []
            return
        }
        demoStage = UserDefaults.standard.string(forKey: Self.demoStageKey(id)).map(DemoStage.init(stored:)) ?? .intro
        let key = Self.demoShotsKey(id)
        let keyframes = animator.timeline.keyframes
        let saved = (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:))
        if saved.contains(where: { animator.timeline.keyframe($0) != nil }) {
            demoShotIDs = saved
        } else {
            // Not remembered, or remembered as nothing (older demos could save an empty list,
            // after which no new shot ever counted): the demo's own shots are its first ones,
            // as many as it came with. Anything after them is the viewer's.
            let count = StarterScene.walkHome.shots.count
            demoShotIDs = keyframes.count >= count ? keyframes.prefix(count).map(\.id) : keyframes.map(\.id)
            if !demoShotIDs.isEmpty { UserDefaults.standard.set(demoShotIDs.map(\.uuidString), forKey: key) }
        }
    }

    func setDemoStage(_ stage: DemoStage) {
        guard demoStage != nil, let id = currentProject?.id else { return }
        demoStage = stage
        UserDefaults.standard.set(stage.rawValue, forKey: Self.demoStageKey(id))
    }

    /// The demo's own shot that came at `index` in the starter, wherever it is now.
    /// Nil once it's been deleted.
    func demoShot(at index: Int) -> Keyframe? {
        guard demoShotIDs.indices.contains(index) else { return nil }
        return animator.timeline.keyframe(demoShotIDs[index])
    }

    /// Gets the demo ready before the viewer steps in: the shots it comes with already have
    /// their photos, and it rests on the last panel, which the viewer's new panel follows.
    func prepareDemoOnOpen() async {
        guard demoStage != nil else { return }
        await loadDefaultBackgroundIfNeeded()
        await prepareDemoPhotos()
        if demoStage != .finished, let last = animator.timeline.keyframes.last, animator.selectedKeyframeID != last.id {
            selectKeyframe(last)
        }
    }

    // MARK: The activity

    /// The activity's three steps, in order.
    enum DemoStep: Int, CaseIterable {
        /// Add a shot of your own.
        case addShot
        /// Pose the character in it, with one tap.
        case pose
        /// Take its photo.
        case photo
    }

    var demoActivity: StarterScene.DemoActivity? { demoStage == nil ? nil : StarterScene.walkHome.demoActivity }

    /// The character the activity poses.
    var demoCharacterID: ObjectID? {
        guard let activity = demoActivity else { return nil }
        return characters.first { $0.name == activity.character }?.id
    }

    /// The shot the viewer added: the first one that isn't one of the demo's own. However it
    /// was added (the activity's button or the storyboard's Add Shot), it counts.
    var demoNewShot: Keyframe? {
        guard demoStage != nil, !demoShotIDs.isEmpty else { return nil }
        let own = Set(demoShotIDs)
        return animator.timeline.keyframes.first { !own.contains($0.id) }
    }

    /// Where the viewer is in the activity. Nil while the scene plays first, once it's
    /// finished, and in every other project. Worked out from the storyboard itself, so
    /// deleting the new shot simply goes back to the first step.
    var demoStep: DemoStep? {
        // While the scene first plays too, so nothing done meanwhile goes unnoticed.
        guard demoStage == .activity || demoStage == .intro, !demoShotIDs.isEmpty, demoActivity != nil else { return nil }
        guard let shot = demoNewShot else { return .addShot }
        return isDemoCharacterPosed(in: shot) ? .photo : .pose
    }

    /// The character has the activity's pose in this shot (for a wave, any pose with a hand up,
    /// so posing by hand in the Pose Studio counts too): live in the set while the shot is
    /// showing (so the step checks off the moment it's posed), else as saved.
    func isDemoCharacterPosed(in shot: Keyframe) -> Bool {
        guard let activity = demoActivity, let id = demoCharacterID else { return false }
        if animator.selectedKeyframeID == shot.id, !animator.isPlaying, let object = workspace.object(withID: id) {
            _ = poseEditor.revision
            if let pose = poseEditor.pose(of: object) { return pose.looksLike(activity.pose) }
        }
        return shot.characterPoses[id]?.looksLike(activity.pose) ?? false
    }

    /// The panel number the viewer's shot has, or will have once it's added: right after the
    /// last panel.
    var demoNewPanelNumber: Int {
        if let shot = demoNewShot, let label = animator.timeline.label(of: shot.id) { return label.panel }
        let keyframes = animator.timeline.keyframes
        return keyframes.last.flatMap { animator.timeline.label(of: $0.id)?.panel }.map { $0 + 1 } ?? keyframes.count + 1
    }

    /// Step 2's first part: the character is picked, so its quick poses are showing.
    var isDemoCharacterSelected: Bool {
        demoCharacterID != nil && selectedObjectID == demoCharacterID
    }

    /// The storyboard marks this shot as the viewer's until the demo is finished.
    func isDemoYourShot(_ id: Keyframe.ID) -> Bool {
        demoStage == .activity && demoNewShot?.id == id
    }

    /// Adding a shot before the scene has finished playing: skip the rest of the opening and
    /// go straight to the activity, so the shot counts as step 1 right away.
    func demoSkipIntroForNewShot() {
        guard demoStage == .intro else { return }
        demoIntroTask?.cancel()
        demoIntroTask = nil
        animator.pause()
        setDemoStage(.activity)
        Task { await prepareDemoPhotos() }
    }

    /// Step 1: a new shot after the last one, holding the final moment, so it reads as what
    /// happens next (`addKeyframe` puts it there during this step).
    func demoAddShot() {
        guard demoStep == .addShot else { return }
        finishTakingPhoto()
        addKeyframe()
    }

    /// Step 2: the character takes the pose in the new shot, saved into it right away.
    func demoPoseCharacter() {
        guard let shot = demoNewShot, let activity = demoActivity, let id = demoCharacterID, !isProtected(id) else { return }
        finishTakingPhoto()
        if animator.selectedKeyframeID != shot.id { selectKeyframe(shot) }
        selectObject(id)
        applyPreset(activity.pose)
        finishSceneEdit()
    }

    /// Step 3: opens the camera on the new shot.
    func demoTakePhoto() {
        guard let shot = demoNewShot else { return }
        if animator.selectedKeyframeID != shot.id { selectKeyframe(shot) }
        selectObject(nil)
        isCustomizing = false
        beginTakingPhoto()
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

    /// Plays every shot once from the start, then fills in the ready-made photos and starts
    /// the activity. Watch Again runs it any time in the demo.
    func playDemoIntro() {
        guard demoStage != nil, animator.timeline.canPlay, let first = animator.timeline.keyframes.first else { return }
        demoIntroTask?.cancel()
        finishTakingPhoto()
        selectKeyframe(first)
        animator.play()
        demoIntroTask = Task { [weak self] in
            // Plays through once. With Loop Playback on, playback never ends by itself, so it's
            // paused when it wraps back to the start (the loop setting itself is left alone).
            var lastPlayhead = self?.animator.playhead ?? 0
            while let animator = self?.animator, animator.isPlaying {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
                if animator.playhead < lastPlayhead {
                    animator.pause()
                    break
                }
                lastPlayhead = animator.playhead
            }
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            // Rest on the last shot: the activity's new shot follows on from it.
            if self.demoStage != .finished, let last = self.animator.timeline.keyframes.last {
                self.selectKeyframe(last)
            }
            if self.demoStage == .intro { self.setDemoStage(.activity) }
            self.demoIntroTask = nil
            await self.prepareDemoPhotos()
        }
    }

    /// Renders the photos the demo comes with, for any of those shots still without one,
    /// from fixed angles around the base. Each lands on its shot as it's ready.
    /// Once they're all in, the demo finishes if every shot now has a photo (the viewer may
    /// have photographed their shot while these were still rendering).
    func prepareDemoPhotos() async {
        guard demoStage != nil, !isPreparingDemoPhotos, let background else { return }
        let projectID = currentProject?.id
        // By the demo's own shots, so a deleted or moved shot never gets another's photo.
        let wanted = StarterScene.walkHome.photoAngles
            .compactMap { index, angle in demoShot(at: index).map { (index, $0.id, angle) } }
            .filter { photos.primaryPhoto(for: $0.1) == nil }
            .sorted { $0.0 < $1.0 }
        guard !wanted.isEmpty else {
            demoPhotoTaken()
            return
        }
        isPreparingDemoPhotos = true

        for (_, id, angle) in wanted {
            // Stop if the project changed (such as Start Over) while a photo was rendering.
            guard currentProject?.id == projectID else { break }
            guard let keyframe = animator.timeline.keyframe(id) else { continue }
            let timeline = animator.timeline
            let snapshot = workspace.snapshot(at: keyframe.poses, characterPoses: keyframe.characterPoses,
                                              keyframedObjects: timeline.keyframedObjectIDs,
                                              holds: timeline.heldProps(at: keyframe.time))
            let camera = workspace.baseCamera(eye: angle.eye, target: angle.target, lens: angle.lens)
            guard let image = try? await CompositionRenderer().render(
                    snapshot: snapshot, backdrop: workspace.backdrop, backdropPose: nil, background: background.image,
                    camera: camera, lighting: captureLighting, look: captureLook),
                  // The project may have changed, or the shot been deleted or photographed, while this rendered.
                  currentProject?.id == projectID,
                  animator.timeline.keyframe(keyframe.id) != nil, photos.primaryPhoto(for: keyframe.id) == nil,
                  let photo = photos.add(image, lens: angle.lens, keyframe: keyframe.id, camera: camera,
                                         lighting: captureLighting, look: captureLook)
            else { continue }
            photos.setPrimary(photo)
            photoLanding = PhotoLanding(keyframeID: keyframe.id, count: (photoLanding?.count ?? 0) + 1)
            exports.invalidate()
            documentChanged()
        }
        isPreparingDemoPhotos = false

        if currentProject?.id != projectID {
            // A different demo opened meanwhile (Start Over): its own photos were skipped while
            // these rendered, so fill them in now, unless its opening is still to play.
            if demoStage != nil, demoStage != .intro, demoIntroTask == nil { await prepareDemoPhotos() }
            return
        }
        demoPhotoTaken()
    }

    // MARK: Finish

    /// After a photo is filed: once the viewer's new shot has its photo (and the demo's own
    /// shots have theirs), the demo is finished and the storyboard is presented, after a
    /// moment for the photo to land.
    func demoPhotoTaken() {
        guard demoStage == .activity, let shot = demoNewShot, photos.primaryPhoto(for: shot.id) != nil else { return }
        let ownStillMissing = demoShotIDs.contains { id in
            animator.timeline.keyframe(id) != nil && photos.primaryPhoto(for: id) == nil
        }
        guard !ownStillMissing else { return }
        setDemoStage(.finished)
        let projectID = currentProject?.id
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            // Not if the viewer has left, or started over, in the meantime.
            guard let self, self.currentProject?.id == projectID, self.demoStage == .finished else { return }
            self.finishedFilmRequest += 1
        }
    }
}

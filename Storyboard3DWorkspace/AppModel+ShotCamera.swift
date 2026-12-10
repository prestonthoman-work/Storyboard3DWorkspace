//
//  AppModel+ShotCamera.swift
//  Storyboard3DWorkspace
//

import RealityKit
import SwiftUI

/// The shot camera: an independently placed virtual camera, separate from the viewer's head.
///
/// - The viewer explores the set freely; nothing they do with their head moves the camera.
/// - The camera is placed by hand (grab and move), aimed with deliberate controls, or put
///   where the viewer stands once with Use My View.
/// - It's stored in the set's space, so moving or spinning the base keeps the composition.
/// - Each shot saves its own composition. Selecting a shot restores it; a changed camera is
///   saved into the selected shot by Update, Done, or taking a photo.
extension AppModel {
    // MARK: Following the shot camera

    /// Keeps the camera's model, the capture settings, and saving in step with `shotCamera`.
    func shotCameraDidChange(from old: ShotCamera) {
        workspace.shotCameraRig.setPose(shotCamera)
        if capture.lens != shotCamera.lens { capture.lens = shotCamera.lens }
        if capture.look.format != shotCamera.format { capture.look.format = shotCamera.format }
        if shotCamera != old, !isFollowingTimeline { documentChanged() }
    }

    /// Shows the camera's model and guides while composing (and while a photo develops).
    func refreshShotCameraPresentation() {
        workspace.shotCameraRig.setVisible(isShotCameraVisible)
    }

    /// The timeline was applied (a shot selected, the timeline scrubbed or playing): the camera
    /// takes the timeline's composition there. Re-applying the same composition to the same shot
    /// leaves an unsaved camera change alone.
    func timelineShotApplied(_ shot: ShotCamera?) {
        guard let shot else { return }
        let keyframe = animator.selectedKeyframeID
        if let last = lastAppliedShot, last.keyframe == keyframe, last.shot == shot { return }
        markShotApplied(shot, keyframe: keyframe)
        guard shotCamera != shot else { return }
        isFollowingTimeline = true
        shotCamera = shot
        isFollowingTimeline = false
    }

    func markShotApplied(_ shot: ShotCamera, keyframe: Keyframe.ID?) {
        lastAppliedShot = (keyframe, shot)
    }

    /// Before leaving a shot with an unsaved camera change, records an undo step so the change
    /// can be brought back, and says so.
    func keepUnsavedShotUndoable() {
        guard isShotChanged, let id = animator.selectedKeyframeID else { return }
        checkpoint()
        let message = "Your camera change to \(shotName(id)) wasn't saved. Undo brings it back."
        keyframeNotice = message
        shotCameraNotice = message
    }

    /// The composition a shot starts with when it has none (projects saved before shot
    /// cameras), in order of preference:
    /// 1. its storyboard photo's angle, so the animatic keeps the framing the old photo-based
    ///    camera path gave it. Older photos saved their camera in room space and the base's
    ///    room position isn't saved, so this reads it against where the set is now (as the
    ///    old animatic did);
    /// 2. in the demo, the ready-made angle of the demo's own shot (matched by ID, so added or
    ///    reordered shots never take another shot's angle);
    /// 3. a three-quarter view from the front of the set.
    func startingShot(for keyframe: Keyframe) -> ShotCamera {
        if let photo = photos.primaryPhoto(for: keyframe.id) {
            if let shot = photo.shot { return shot }
            if let camera = photo.camera {
                return workspace.shotCamera(fromWorld: camera, format: photo.look.format)
            }
        }
        if let index = starterDemoShotIndex(of: keyframe.id), let angle = StarterScene.walkHome.photoAngles[index] {
            return .looking(from: angle.eye, at: angle.target, lens: angle.lens, format: captureLook.format)
        }
        return .standard(baseRadius: workspace.baseRadius, lens: captureLens, format: captureLook.format)
    }

    /// Where a shot came in the demo starter, while the open project is the demo. Read from the
    /// saved list of the demo's own shots, since this runs while a project is restored, before
    /// `demoShotIDs` is refreshed. With no saved list, only a timeline that still has exactly the
    /// starter's shots is trusted.
    private func starterDemoShotIndex(of id: Keyframe.ID) -> Int? {
        guard isDemoProject, let project = currentProject?.id else { return nil }
        let saved = (UserDefaults.standard.stringArray(forKey: Self.demoShotsKey(project)) ?? [])
            .compactMap(UUID.init(uuidString:))
        if saved.contains(where: { animator.timeline.keyframe($0) != nil }) {
            return saved.firstIndex(of: id)
        }
        let keyframes = animator.timeline.keyframes
        guard keyframes.count == StarterScene.walkHome.shots.count else { return nil }
        return keyframes.firstIndex { $0.id == id }
    }

    // MARK: The selected shot

    /// The selected shot's saved composition.
    var savedShot: ShotCamera? { animator.selectedKeyframe?.shot }

    /// The camera has been moved, aimed, or its lens or frame changed since the selected shot
    /// was saved.
    var isShotChanged: Bool {
        guard !animator.isPlaying, let saved = savedShot else { return false }
        return !shotCamera.matches(saved)
    }

    /// Update Shot: saves the camera into the selected shot. Its photos are re-shot to match
    /// (or taken off it, with re-shooting off).
    func updateSelectedShot() {
        guard let id = animator.selectedKeyframeID, isShotChanged else { return }
        checkpoint()
        animator.setShot(shotCamera, for: id)
        markShotApplied(shotCamera, keyframe: id)
        lastShotUpdate = (id, .now)
        shotCameraNotice = nil
        keyframesChanged([id], shotChanged: true)
        exports.invalidate()
        documentChanged()
    }

    /// Revert: puts the camera back to the selected shot's saved composition.
    func revertShot() {
        guard let saved = savedShot, isShotChanged else { return }
        checkpoint()
        shotCamera = saved
        shotCameraNotice = nil
    }

    /// The camera glides from this shot into the next during playback and the animatic,
    /// instead of cutting.
    func setCameraMoves(_ moves: Bool, forKeyframe id: Keyframe.ID) {
        guard animator.timeline.keyframe(id)?.cameraMoves != moves else { return }
        checkpoint()
        animator.setCameraMoves(moves, for: id)
        exports.invalidate()
        documentChanged()
    }

    /// Whether the camera-move choice applies to a shot: not the last one, not one that holds
    /// and cuts, and not the last shot of a scene.
    func canMoveCamera(from id: Keyframe.ID) -> Bool {
        let timeline = animator.timeline
        guard let index = timeline.index(of: id), index + 1 < timeline.keyframes.count else { return false }
        return !timeline.keyframes[index].holds && !timeline.startsScene(at: index + 1)
    }

    // MARK: Placing the camera

    /// Use My View: puts the camera where the viewer is standing, facing where they look, once.
    /// It doesn't follow their head afterward.
    func useMyView() {
        animator.pause()
        checkpoint()
        let head = capture.viewerCamera()
        var shot = workspace.shotCamera(fromWorld: head, format: shotCamera.format)
        shot.lens = shotCamera.lens
        shot.backdrop = shotCamera.backdrop
        shotCamera = shot
        shotCameraNotice = SpatialTrackingService.shared.viewerTransform == nil
            ? "Head tracking isn't available here, so the camera was placed at a standing viewpoint facing the set."
            : "Placed where you're standing, facing where you looked. It stays put now: step aside to see it."
    }

    /// Reset: back to the standard three-quarter view from the front of the set, keeping the
    /// lens, frame shape, and backdrop.
    func resetShotCamera() {
        animator.pause()
        checkpoint()
        var shot = ShotCamera.standard(baseRadius: workspace.baseRadius, lens: shotCamera.lens, format: shotCamera.format)
        shot.backdrop = shotCamera.backdrop
        shotCamera = shot
        shotCameraNotice = nil
    }

    /// Aim at Subject: turns the camera to look at the selected object, or the middle of the
    /// set, without moving it.
    func aimShotCameraAtSubject() {
        checkpoint()
        shotCamera.aim(at: shotSubject)
        shotCameraNotice = nil
    }

    /// Call when a slider or a run of steps starts, so the whole adjustment undoes at once.
    func beginShotCameraEdit() {
        animator.pause()
        checkpoint()
        shotCameraNotice = nil
    }

    /// What the camera's distance is measured from: the selected object, else the middle of the set.
    var shotSubject: SIMD3<Float> {
        selectedObjectID.flatMap { workspace.subjectCenter(of: $0) } ?? workspace.setSubjectCenter()
    }

    var shotSubjectName: String {
        selectedObjectID.flatMap { id in objects.first { $0.id == id }?.name } ?? "the set"
    }

    static let shotHeightRange: ClosedRange<Float> = -0.02...0.6
    static let shotDistanceRange: ClosedRange<Float> = ShotCamera.minimumDistance...1.5

    /// Degrees turned left (positive) or right.
    var shotPan: Float {
        get { shotCamera.pan }
        set { shotCamera.pan = newValue }
    }

    /// Degrees tilted up (positive) or down.
    var shotTilt: Float {
        get { shotCamera.tilt }
        set { shotCamera.tilt = newValue }
    }

    /// The lens's height above the set's surface, in meters.
    var shotHeight: Float {
        get { shotCamera.position.y }
        set { shotCamera.position.y = min(max(newValue, Self.shotHeightRange.lowerBound), Self.shotHeightRange.upperBound) }
    }

    /// How far the lens is from the subject, in meters. Changing it moves the camera along the
    /// line to the subject, keeping where it points (a dolly in or out).
    var shotDistance: Float {
        get { simd_distance(shotCamera.position, shotSubject) }
        set { shotCamera.setDistance(min(max(newValue, Self.shotDistanceRange.lowerBound), Self.shotDistanceRange.upperBound), from: shotSubject) }
    }

    /// One press of a step button: an undoable nudge.
    func nudgeShot(pan: Float = 0, tilt: Float = 0, height: Float = 0, distance: Float = 0) {
        beginShotCameraEdit()
        if pan != 0 { shotPan += pan }
        if tilt != 0 { shotTilt += tilt }
        if height != 0 { shotHeight += height }
        if distance != 0 { shotDistance += distance }
    }

    // MARK: Grabbing the camera

    func shotCameraGrabBegan() {
        animator.pause()
        checkpoint()
        shotCameraNotice = nil
        workspace.shotCameraRig.setHeld(true)
        SoundEffects.play(.grab, on: workspace.shotCameraRig.camera, gain: -14)
    }

    /// The camera moved in the hand: it keeps its aim, only its position changes.
    func shotCameraGrabMoved() {
        guard let position = workspace.shotCameraRig.cameraPositionInSet() else { return }
        shotCamera.position = position
    }

    func shotCameraGrabEnded() {
        shotCameraGrabMoved()
        workspace.shotCameraRig.setHeld(false)
        workspace.shotCameraRig.setPose(shotCamera)
    }

    // MARK: Aiming by hand

    /// Where an aim drag started: the camera's pan and tilt, and the heading and pitch from the
    /// lens to the hand. Later hand positions turn the camera by how far they've swung from there,
    /// so the spot that was pinched stays under the hand and the camera doesn't jump.
    struct ShotAimDrag {
        var pan: Float
        var tilt: Float
        var heading: Float
        var pitch: Float
    }

    /// The framing guide is being dragged to `point` (scene space): pan and tilt the camera to
    /// follow the hand. The horizon stays level; the camera never moves, only turns.
    func dragShotAim(to point: SIMD3<Float>) {
        guard let hand = workspace.shotCameraRig.setSpacePoint(fromScene: point),
              let angles = Self.headingAndPitch(from: shotCamera.position, to: hand) else { return }
        guard let drag = shotAimDrag else {
            beginShotCameraEdit()
            workspace.shotCameraRig.showInHand(true)
            shotAimDrag = ShotAimDrag(pan: shotCamera.pan, tilt: shotCamera.tilt, heading: angles.heading, pitch: angles.pitch)
            return
        }
        var turn = angles.heading - drag.heading
        turn -= 360 * (turn / 360).rounded()
        let tilt = min(max(drag.tilt + angles.pitch - drag.pitch, ShotCamera.tiltRange.lowerBound),
                       ShotCamera.tiltRange.upperBound)
        shotCamera.orientation = ShotCamera.orientation(pan: drag.pan + turn, tilt: tilt)
    }

    func endShotAimDrag() {
        guard shotAimDrag != nil else { return }
        shotAimDrag = nil
        workspace.shotCameraRig.showInHand(false)
    }

    /// Degrees around (0 toward the set's back, positive to the left, like `ShotCamera.pan`) and
    /// up from `eye` to `point`. Nil when the point is too close to the lens to give a direction.
    nonisolated static func headingAndPitch(from eye: SIMD3<Float>, to point: SIMD3<Float>) -> (heading: Float, pitch: Float)? {
        let direction = point - eye
        let length = simd_length(direction)
        guard length > 0.01 else { return nil }
        let d = direction / length
        return (atan2(-d.x, -d.z) * 180 / .pi, asin(min(max(d.y, -1), 1)) * 180 / .pi)
    }

    // MARK: Live preview

    /// Starts the live preview (while the compose panel is showing).
    func startShotPreview() {
        shotPreview.start(key: { [weak self] in self?.shotPreviewKey() },
                          frame: { [weak self] in self?.shotPreviewFrame() })
    }

    func stopShotPreview() {
        shotPreview.stop()
    }

    /// A cheap fingerprint of everything the preview shows: the set's poses, the camera, the
    /// lighting and look, and the backdrop. Nil while a photo renders, so the two don't compete
    /// (the photo is taken from the same state, so nothing is missed).
    func shotPreviewKey() -> ShotPreviewController.Key? {
        guard !capture.isRendering, let resolved = backdrops.resolve(shotCamera.backdrop) else { return nil }
        return ShotPreviewController.Key(
            scene: ShotPreviewController.sceneFingerprint(of: workspace.baseAnchor, revision: editRevision),
            camera: shotCamera, lighting: captureLighting, look: captureLook,
            backdropImage: ObjectIdentifier(resolved.image.image), framing: resolved.backdrop.framing)
    }

    /// What the preview draws: the set as it is now, from the shot camera, with the photo's
    /// lighting, look, and backdrop. Nil while a photo renders.
    func shotPreviewFrame() -> ShotPreviewController.Frame? {
        guard !capture.isRendering, let backdrop = renderBackdrop(for: shotCamera) else { return nil }
        return ShotPreviewController.Frame(
            snapshot: CompositionRenderer.snapshot(of: workspace.baseAnchor),
            camera: workspace.captureCamera(for: shotCamera), lighting: captureLighting, look: captureLook,
            backdrop: backdrop)
    }
}

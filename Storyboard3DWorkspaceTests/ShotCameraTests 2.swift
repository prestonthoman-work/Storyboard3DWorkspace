//
//  ShotCameraTests.swift
//  Storyboard3DWorkspaceTests
//

import CoreGraphics
import Foundation
import RealityKit
import Testing
import simd
import UIKit
@testable import Storyboard3DWorkspace

/// How far apart two points are allowed to be and still count as the same.
private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 1e-4) -> Bool {
    simd_distance(a, b) < tolerance
}

private func sameRotation(_ a: simd_quatf, _ b: simd_quatf, _ tolerance: Float = 1e-4) -> Bool {
    abs(simd_dot(a.vector, b.vector)) > 1 - tolerance
}

/// A point in the camera's own space (x right, y up, -z ahead): where it lands in the picture.
private func inCameraSpace(_ point: SIMD3<Float>, _ camera: CaptureCamera) -> SIMD3<Float> {
    camera.orientation.inverse.act(point - camera.position)
}

/// The average per-channel difference between two images, 0–255.
private func meanDifference(_ a: CGImage, _ b: CGImage) -> Double {
    let width = min(a.width, b.width), height = min(a.height, b.height)
    func pixels(_ image: CGImage) -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(data: &buffer, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
    let pa = pixels(a), pb = pixels(b)
    var total = 0
    for index in pa.indices where index % 4 != 3 { total += abs(Int(pa[index]) - Int(pb[index])) }
    return Double(total) / Double(width * height * 3)
}

// MARK: - Backgrounds

struct ShotBackdropTests {
    @Test func oldShotsLoadWithTheProjectsBackground() throws {
        let old = #"{"position":[0,0.1,0.3],"rotation":[0,0,0,1],"lens":35,"format":"widescreen"}"#
        let shot = try JSONDecoder().decode(ShotCamera.self, from: Data(old.utf8))
        #expect(shot.backdrop == nil)
    }

    @Test func aShotsBackgroundIsSavedWithIt() throws {
        let id = UUID()
        for backdrop in [ShotBackdrop.sky, ShotBackdrop(.neutral(.paper)), ShotBackdrop(.image(id), zoom: 1.8, offset: [0.4, -0.2])] {
            let shot = ShotCamera(position: [0, 0.1, 0.3], pan: 10, tilt: -5, backdrop: backdrop)
            let decoded = try JSONDecoder().decode(ShotCamera.self, from: JSONEncoder().encode(shot))
            #expect(decoded.backdrop == backdrop)
            #expect(decoded.matches(shot))
        }
        // A different background is a different composition.
        let a = ShotCamera(position: .zero, pan: 0, tilt: 0, backdrop: .sky)
        var b = a
        b.backdrop = ShotBackdrop(.neutral(.gray))
        #expect(!a.matches(b))
    }

    @Test func theBackdropAlwaysFillsTheFrameWithoutStretching() {
        let depth: Float = 1.2, fov = CaptureLens.standard.verticalFOV
        let frameHeight = 2 * depth * tan(fov / 2)
        let frame = SIMD2(frameHeight * CaptureLens.aspect, frameHeight)
        for aspect: Float in [0.5, 1, 16.0 / 9, 3] {
            for zoom: Float in [1, 2, 3] {
                for offset: SIMD2<Float> in [.zero, [1, 1], [-1, 0.5]] {
                    let placement = CompositionRenderer.backdropPlacement(
                        depth: depth, verticalFOV: fov, imageAspect: aspect, margin: 0,
                        framing: BackdropFraming(zoom: zoom, offset: offset))
                    // The image keeps its shape...
                    #expect(abs(placement.size.x / placement.size.y - aspect) < 1e-3)
                    // ...and its edges stay outside the frame, wherever it's moved.
                    let low = placement.offset - placement.size / 2, high = placement.offset + placement.size / 2
                    #expect(low.x <= -frame.x / 2 + 1e-4 && high.x >= frame.x / 2 - 1e-4)
                    #expect(low.y <= -frame.y / 2 + 1e-4 && high.y >= frame.y / 2 - 1e-4)
                }
            }
        }
    }

    @Test func neutralBackgroundsNeedNoFiles() {
        for tone in NeutralBackdrop.allCases {
            #expect(tone.makeImage() != nil)
            #expect(!ShotBackdrop(.neutral(tone)).canAdjustFraming)
        }
    }
}

// MARK: - The camera's math

struct ShotCameraMathTests {
    @Test func panAndTiltReadBackWhatWasSet() {
        var camera = ShotCamera(position: [0, 0.1, 0.3], pan: 30, tilt: -12)
        #expect(abs(camera.pan - 30) < 0.01)
        #expect(abs(camera.tilt + 12) < 0.01)
        camera.pan = -150
        #expect(abs(camera.pan + 150) < 0.01)
        #expect(abs(camera.tilt + 12) < 0.01)
        camera.tilt = 200
        #expect(camera.tilt <= ShotCamera.tiltRange.upperBound + 0.01)
        // Pan 0 looks toward the set's back; positive pan turns left.
        #expect(close(ShotCamera(position: .zero, pan: 0, tilt: 0).forward, [0, 0, -1]))
        #expect(close(ShotCamera(position: .zero, pan: 90, tilt: 0).forward, [-1, 0, 0]))
    }

    @Test func aimingPointsAtTheTargetWithALevelHorizon() {
        let camera = ShotCamera.looking(from: [0.2, 0.15, 0.3], at: [0, 0.03, 0])
        #expect(close(camera.forward, simd_normalize(SIMD3<Float>(0, 0.03, 0) - [0.2, 0.15, 0.3])))
        let right = camera.orientation.act([1, 0, 0])
        #expect(abs(right.y) < 1e-5)
    }

    @Test func distanceMovesAlongTheLineAndKeepsTheAim() {
        var camera = ShotCamera.looking(from: [0, 0.1, 0.4], at: [0, 0.03, 0])
        let aim = camera.orientation
        camera.setDistance(0.2, from: [0, 0.03, 0])
        #expect(abs(simd_distance(camera.position, [0, 0.03, 0]) - 0.2) < 1e-5)
        #expect(sameRotation(camera.orientation, aim))
    }

    @Test func roomAndSetSpaceConvertBothWays() {
        let setToWorld = Transform(scale: .one, rotation: simd_quatf(angle: 1.1, axis: [0, 1, 0]),
                                   translation: [0.4, 0.8, -1.2]).matrix
        let shot = ShotCamera(position: [0.05, 0.08, 0.3], pan: 12, tilt: -9, lens: .normal, format: .scope)
        let world = shot.captureCamera(setToWorld: setToWorld)
        #expect(world.lens == .normal)
        let back = ShotCamera(world: world, setToWorld: setToWorld, format: .scope)
        #expect(back.matches(shot))
    }

    @Test func useMyViewRemovesRoll() {
        let rolled = simd_quatf(angle: 0.3, axis: [0, 0, 1]) * simd_quatf(angle: 0.2, axis: [0, 1, 0])
        let shot = ShotCamera(world: CaptureCamera(position: [0, 1.4, 0], orientation: rolled, lens: .standard),
                              setToWorld: matrix_identity_float4x4, format: .widescreen)
        #expect(abs(shot.orientation.act([1, 0, 0]).y) < 1e-4)
    }

    @Test func savesAndReadsBack() throws {
        let shot = ShotCamera(position: [0.1, 0.2, 0.3], pan: 40, tilt: -5, lens: CaptureLens(70), format: .vertical)
        let decoded = try JSONDecoder().decode(ShotCamera.self, from: JSONEncoder().encode(shot))
        #expect(decoded.matches(shot))
        // Missing lens and frame fall back to the defaults.
        let bare = #"{"position":[0,0.1,0.3],"rotation":[0,0,0,1]}"#
        let old = try JSONDecoder().decode(ShotCamera.self, from: Data(bare.utf8))
        #expect(old.lens == .standard && old.format == .widescreen)
    }
}

// MARK: - Shots on the timeline

@MainActor
struct ShotTimelineTests {
    private func timeline(moves: Bool = false, holds: Bool = false, newScene: Bool = false) -> (KeyframeTimeline, ShotCamera, ShotCamera) {
        let a = ShotCamera(position: [0, 0.1, 0.3], pan: 0, tilt: 0, lens: .wide)
        let b = ShotCamera(position: [0.2, 0.1, 0.1], pan: 60, tilt: -10, lens: .portrait, format: .scope)
        var timeline = KeyframeTimeline()
        let first = timeline.append([:])
        let second = timeline.append([:])
        timeline.setShot(a, for: first.id)
        timeline.setShot(b, for: second.id)
        timeline.setCameraMoves(moves, for: first.id)
        timeline.setHolds(holds, for: first.id)
        if newScene { timeline.setStartsScene(true, for: second.id) }
        return (timeline, a, b)
    }

    @Test func theCameraCutsBetweenShotsByDefault() throws {
        let (timeline, a, b) = timeline()
        #expect(try #require(timeline.shot(at: 0)).matches(a))
        #expect(try #require(timeline.shot(at: 0.5)).matches(a))
        #expect(try #require(timeline.shot(at: 1)).matches(b))
    }

    @Test func cameraMovesGlidesToTheNextShot() throws {
        let (timeline, a, b) = timeline(moves: true)
        let middle = try #require(timeline.shot(at: 0.5))
        #expect(!middle.matches(a) && !middle.matches(b))
        #expect(close(middle.position, (a.position + b.position) / 2, 1e-3))
        #expect(try #require(timeline.shot(at: 1)).matches(b))
    }

    @Test func holdsAndNewScenesAlwaysCut() throws {
        let (held, a, _) = timeline(moves: true, holds: true)
        #expect(try #require(held.shot(at: 0.5)).matches(a))
        let (cut, a2, _) = timeline(moves: true, newScene: true)
        #expect(try #require(cut.shot(at: 0.5)).matches(a2))
    }

    @Test func theAnimaticPathFollowsTheSameRules() throws {
        let (cuts, a, _) = timeline()
        let path = ExportController.cameraPath(for: cuts, setToWorld: matrix_identity_float4x4)
        let frame = try #require(path.frame(at: 0.5))
        #expect(close(frame.camera.position, a.position))
        let (glides, a2, b2) = timeline(moves: true)
        let moving = try #require(ExportController.cameraPath(for: glides, setToWorld: matrix_identity_float4x4).frame(at: 0.5))
        #expect(close(moving.camera.position, (a2.position + b2.position) / 2, 1e-3))
    }

    @Test func duplicatesAndSavedStateKeepTheShot() throws {
        var (timeline, a, _) = timeline(moves: true)
        let first = timeline.keyframes[0]
        let duplicated = timeline.duplicate(first.id)
        let copy = try #require(duplicated)
        #expect(copy.shot?.matches(a) == true && copy.cameraMoves)
        let restored = Keyframe(ProjectState.KeyframeState(first))
        #expect(restored.shot?.matches(a) == true && restored.cameraMoves)
    }
}

// MARK: - Through the app

extension SharedStateTests {
    @MainActor
    @Suite(.serialized)
    struct ShotCameraAppTests {
        let storage: URL

        init() throws {
            storage = FileManager.default.temporaryDirectory.appending(path: "ShotCameraTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
            ProjectStore.storageOverride = storage
        }

        /// The Walk Home starter: a set with two characters and four shots, each with a camera.
        private func makeApp() async throws -> AppModel {
            let app = AppModel()
            #expect(await app.createProject(from: .walkHome))
            #expect(app.animator.timeline.keyframes.count >= 2)
            return app
        }

        private func head(at position: SIMD3<Float>, yaw: Float) -> simd_float4x4 {
            Transform(scale: .one, rotation: simd_quatf(angle: yaw, axis: [0, 1, 0]), translation: position).matrix
        }

        // MARK: Independence from the viewer

        @Test func headMovementDoesNotChangeAPlacedShot() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            defer { SpatialTrackingService.shared.simulatedViewerTransform = nil }
            SpatialTrackingService.shared.simulatedViewerTransform = head(at: [0, 1.4, 0], yaw: 0)
            app.beginComposingShot()
            let shot = app.shotCamera
            let camera = app.workspace.captureCamera(for: shot)

            SpatialTrackingService.shared.simulatedViewerTransform = head(at: [0.6, 1.2, 0.4], yaw: 1.2)
            #expect(app.shotCamera == shot)
            let after = app.workspace.captureCamera(for: app.shotCamera)
            #expect(close(after.position, camera.position) && sameRotation(after.orientation, camera.orientation))
            // The preview draws from the shot camera too, not the head.
            let frame = try #require(app.shotPreviewFrame())
            #expect(close(frame.camera.position, camera.position))
        }

        @Test func headMovementDoesNotChangeThePictureOrMoveABackdrop() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            app.captureLook.isFilmGraded = false
            defer { SpatialTrackingService.shared.simulatedViewerTransform = nil }
            SpatialTrackingService.shared.simulatedViewerTransform = head(at: [0, 1.4, 0], yaw: 0)
            app.beginComposingShot()
            await app.shotPreview.draw(try #require(app.shotPreviewFrame()))
            let before = try #require(app.shotPreview.image?.cgImage)
            let keyBefore = app.shotPreviewKey()

            SpatialTrackingService.shared.simulatedViewerTransform = head(at: [-0.5, 1.6, 0.3], yaw: -0.9)
            // Nothing the preview watches changed, so it has nothing new to draw...
            #expect(app.shotPreviewKey() == keyBefore)
            // ...and drawing anyway gives the same picture.
            await app.shotPreview.draw(try #require(app.shotPreviewFrame()))
            let after = try #require(app.shotPreview.image?.cgImage)
            #expect(meanDifference(before, after) < 0.5)
            // No backdrop entity anywhere in the room.
            #expect(app.workspace.root.findEntity(named: "Backdrop") == nil)
        }

        @Test func useMyViewPlacesTheCameraOnceThenLeavesItIndependent() async throws {
            let app = try await makeApp()
            defer { SpatialTrackingService.shared.simulatedViewerTransform = nil }
            let pose = head(at: [0.1, 1.35, 0.2], yaw: 0.4)
            SpatialTrackingService.shared.simulatedViewerTransform = pose
            app.useMyView()
            let placed = app.workspace.captureCamera(for: app.shotCamera)
            #expect(close(placed.position, SIMD3(pose.columns.3.x, pose.columns.3.y, pose.columns.3.z), 1e-3))
            let saved = app.shotCamera

            SpatialTrackingService.shared.simulatedViewerTransform = head(at: [-0.5, 1.6, 0.9], yaw: -1)
            #expect(app.shotCamera == saved)
            #expect(app.isShotChanged)
            app.undo()
            #expect(!app.isShotChanged)
        }

        @Test func movingACharacterDoesNotMoveTheCamera() async throws {
            let app = try await makeApp()
            let character = try #require(app.characters.first)
            let shot = app.shotCamera
            let entity = try #require(app.workspace.object(withID: character.id))
            entity.position.x += 0.05
            app.sceneEdited()
            app.flushAutoSave()
            #expect(app.shotCamera == shot)
            #expect(!app.isShotChanged)
        }

        // MARK: Workspace rotation

        @Test func spinningOrMovingTheBaseKeepsTheComposition() async throws {
            let app = try await makeApp()
            let character = try #require(app.characters.first)
            let entity = try #require(app.workspace.object(withID: character.id))
            let saved = try #require(app.savedShot)
            let before = inCameraSpace(entity.position(relativeTo: nil), app.workspace.captureCamera(for: app.shotCamera))

            app.workspace.setBaseSpin(1.3)
            app.workspace.baseAnchor.position += [0.3, 0, -0.2]
            let after = inCameraSpace(entity.position(relativeTo: nil), app.workspace.captureCamera(for: app.shotCamera))
            #expect(close(before, after, 1e-4))
            // Turning the base isn't a camera edit: the saved shot is untouched.
            #expect(app.savedShot == saved)
            #expect(!app.isShotChanged)
        }

        // MARK: Keyframes

        @Test func eachShotRestoresItsOwnComposition() async throws {
            let app = try await makeApp()
            let keyframes = app.animator.timeline.keyframes
            let first = try #require(keyframes[0].shot)
            let second = try #require(keyframes[1].shot)
            #expect(!first.matches(second))
            app.selectKeyframe(keyframes[1])
            #expect(app.shotCamera.matches(second))
            app.selectKeyframe(keyframes[0])
            #expect(app.shotCamera.matches(first))
        }

        @Test func aChangedShotIsFlaggedAndCanBeUpdatedOrReverted() async throws {
            let app = try await makeApp()
            let id = try #require(app.animator.selectedKeyframeID)
            let original = try #require(app.savedShot)
            app.beginComposingShot()
            app.nudgeShot(pan: 15)
            #expect(app.isShotChanged)
            app.revertShot()
            #expect(!app.isShotChanged && app.shotCamera.matches(original))

            app.nudgeShot(height: 0.02)
            app.captureLens = .portrait
            app.updateSelectedShot()
            #expect(!app.isShotChanged)
            let updated = try #require(app.animator.timeline.keyframe(id)?.shot)
            #expect(updated.lens == .portrait && abs(updated.position.y - (original.position.y + 0.02)) < 1e-4)

            // Undo puts the old composition back in the shot, and the camera with it.
            app.undo()
            #expect(app.animator.timeline.keyframe(id)?.shot == original)
        }

        @Test func draggingTheFrameAimsTheCameraWithoutMovingOrRollingIt() async throws {
            let app = try await makeApp()
            app.beginComposingShot()
            let start = app.shotCamera
            let setSpace = app.workspace.objectsContainer
            func reach(_ direction: SIMD3<Float>) -> SIMD3<Float> {
                setSpace.convert(position: start.position + direction * ShotCameraRig.frameDistance, to: nil)
            }

            // Pinch the frame's center, then swing the hand 20° to the left around the lens.
            app.dragShotAim(to: reach(start.forward))
            #expect(app.shotCamera == start)
            let left = simd_quatf(angle: 20 * .pi / 180, axis: [0, 1, 0]).act(start.forward)
            app.dragShotAim(to: reach(left))
            #expect(abs(app.shotCamera.pan - (start.pan + 20)) < 0.1)
            #expect(abs(app.shotCamera.tilt - start.tilt) < 0.1)
            #expect(close(app.shotCamera.position, start.position))
            #expect(sameRotation(app.shotCamera.orientation, ShotCamera.orientation(pan: app.shotCamera.pan, tilt: app.shotCamera.tilt)))

            // Raising the hand tilts up, never past the limit.
            app.dragShotAim(to: reach([0, 1, 0]))
            #expect(app.shotCamera.tilt > start.tilt)
            #expect(app.shotCamera.tilt <= ShotCamera.tiltRange.upperBound + 0.1)
            app.endShotAimDrag()

            // The whole drag is one undo.
            app.undo()
            #expect(app.shotCamera.matches(start))
        }

        @Test func theFramesGripLeavesTheMiddleOpenAndIsSeparateFromTheBody() async throws {
            let app = try await makeApp()
            let rig = app.workspace.shotCameraRig
            #expect(rig.frustum.components.has(ShotCameraAimGripComponent.self))
            #expect(rig.frustum.parent === rig.root)
            #expect(rig.frustum.components[CollisionComponent.self]?.shapes.count == 4)
        }

        @Test func doneSavesAChangedShot() async throws {
            let app = try await makeApp()
            let id = try #require(app.animator.selectedKeyframeID)
            app.beginComposingShot()
            app.nudgeShot(tilt: -6)
            let composed = app.shotCamera
            app.finishComposingShot()
            #expect(app.animator.timeline.keyframe(id)?.shot == composed)
        }

        @Test func leavingAShotWithAnUnsavedChangeCanBeUndone() async throws {
            let app = try await makeApp()
            let keyframes = app.animator.timeline.keyframes
            app.selectKeyframe(keyframes[0])
            app.nudgeShot(pan: 20)
            let edited = app.shotCamera
            app.selectKeyframe(keyframes[1])
            #expect(app.keyframeNotice?.contains("wasn't saved") == true)
            app.undo()
            #expect(app.animator.selectedKeyframeID == keyframes[0].id)
            #expect(app.shotCamera == edited)
        }

        @Test func playingWithAnUnsavedChangeCanBeUndone() async throws {
            let app = try await makeApp()
            let keyframes = app.animator.timeline.keyframes
            app.selectKeyframe(keyframes[0])
            app.nudgeShot(pan: 20)
            let edited = app.shotCamera
            app.togglePlayback()
            #expect(app.animator.isPlaying)
            #expect(app.keyframeNotice?.contains("wasn't saved") == true)
            app.togglePlayback()
            app.undo()
            #expect(app.animator.selectedKeyframeID == keyframes[0].id)
            #expect(app.shotCamera == edited)
        }

        @Test func eachTakeReRendersFromItsOwnFramingUntilTheShotIsUpdated() async throws {
            let app = try await makeApp()
            let keyframe = try #require(app.animator.timeline.keyframes.first)
            let first = try #require(keyframe.shot)
            var second = first
            second.pan += 25
            let image = try #require(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage())
            let takeA = try #require(app.photos.add(image, lens: first.lens, keyframe: keyframe.id,
                                                    camera: app.workspace.captureCamera(for: first), shot: first))
            let takeB = try #require(app.photos.add(image, lens: second.lens, keyframe: keyframe.id,
                                                    camera: app.workspace.captureCamera(for: second), shot: second))
            app.animator.setShot(second, for: keyframe.id)

            // An ordinary edit: each take keeps the framing it was shot with.
            let edit = app.photoSync.prepare([keyframe.id], timeline: app.animator.timeline, canRender: true)
            let shots = Dictionary(uniqueKeysWithValues: edit.jobs.map { ($0.photo.id, $0.shot) })
            #expect(shots[takeA.id] == first)
            #expect(shots[takeB.id] == second)

            // Update: every take is re-framed to the shot's camera.
            let update = app.photoSync.prepare([keyframe.id], timeline: app.animator.timeline, canRender: true,
                                               shotChanged: true)
            #expect(update.jobs.count == 2)
            #expect(update.jobs.allSatisfy { $0.shot == second })
        }

        @Test func newShotsStartFromTheCurrentCamera() async throws {
            let app = try await makeApp()
            app.nudgeShot(distance: 0.05)
            let camera = app.shotCamera
            app.addKeyframe()
            #expect(app.savedShot == camera)
        }

        @Test func cameraEditsUndoAndRedo() async throws {
            let app = try await makeApp()
            let start = app.shotCamera
            app.beginShotCameraEdit()
            app.shotPan += 30
            let turned = app.shotCamera
            app.resetShotCamera()
            app.undo()
            #expect(app.shotCamera == turned)
            app.undo()
            #expect(app.shotCamera == start)
            app.redo()
            #expect(app.shotCamera == turned)
        }

        @Test func cameraMovesIsAnUndoableShotSetting() async throws {
            let app = try await makeApp()
            let id = try #require(app.animator.timeline.keyframes.first?.id)
            #expect(app.canMoveCamera(from: id))
            app.setCameraMoves(true, forKeyframe: id)
            #expect(app.animator.timeline.keyframe(id)?.cameraMoves == true)
            app.undo()
            #expect(app.animator.timeline.keyframe(id)?.cameraMoves == false)
        }

        // MARK: Saving

        @Test func shotsSaveAndReopen() async throws {
            let app = try await makeApp()
            let project = try #require(app.currentProject)
            let keyframes = app.animator.timeline.keyframes
            app.selectKeyframe(keyframes[1])
            app.captureLens = CaptureLens(85)
            app.captureLook.format = .scope
            app.nudgeShot(pan: 10, height: 0.01)
            app.updateSelectedShot()
            app.setCameraMoves(true, forKeyframe: keyframes[0].id)
            let saved = app.shotCamera
            #expect(app.saveNow())

            await app.createProject()
            #expect(await app.openProject(project))
            let reopened = try #require(app.animator.timeline.keyframe(keyframes[1].id)?.shot)
            #expect(reopened.matches(saved))
            #expect(reopened.lens == CaptureLens(85) && reopened.format == .scope)
            #expect(app.animator.timeline.keyframe(keyframes[0].id)?.cameraMoves == true)
            #expect(app.shotCamera.matches(saved))
        }

        @Test func olderProjectsGetAStartingComposition() async throws {
            let app = AppModel()
            await app.createProject()
            app.placeCatalogObject(.house)
            app.addKeyframe()
            app.addKeyframe()
            let project = try #require(app.currentProject)
            #expect(app.saveNow())

            // Strip every camera field, as in a project saved before shot cameras.
            let file = storage.appending(path: "Projects/\(project.id.uuidString)/project.json")
            var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            var state = try #require(json["state"] as? [String: Any])
            state["shotCamera"] = nil
            state["keyframes"] = (state["keyframes"] as? [[String: Any]])?.map { keyframe in
                var keyframe = keyframe
                keyframe["shot"] = nil
                keyframe["cameraMoves"] = nil
                return keyframe
            }
            json["state"] = state
            try JSONSerialization.data(withJSONObject: json).write(to: file)

            await app.createProject()
            #expect(await app.openProject(project))
            #expect(app.animator.timeline.keyframes.count == 2)
            #expect(app.animator.timeline.keyframes.allSatisfy { $0.shot != nil })
            #expect(app.objects.count == 1)
            let standard = ShotCamera.standard(baseRadius: app.workspace.baseRadius, lens: app.captureLens, format: app.captureLook.format)
            #expect(app.shotCamera.matches(standard))
        }

        @Test func olderProjectsKeepTheirPhotoAnglesAsShots() async throws {
            let app = AppModel()
            await app.createProject()
            app.placeCatalogObject(.house)
            app.addKeyframe()
            app.addKeyframe()
            let project = try #require(app.currentProject)
            let first = try #require(app.animator.timeline.keyframes.first)
            // A photo taken from the viewer's head, before shot cameras: a room-space camera, no shot.
            let center = app.workspace.objectsContainer.position(relativeTo: nil)
            let headCamera = CaptureCamera.looking(from: center + [0.3, 0.25, 0.45], at: center, lens: .normal)
            let image = try #require(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage())
            let photo = try #require(app.photos.add(image, lens: .normal, keyframe: first.id, camera: headCamera))
            app.photos.setPrimary(photo)
            #expect(app.saveNow())

            let file = storage.appending(path: "Projects/\(project.id.uuidString)/project.json")
            var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            var state = try #require(json["state"] as? [String: Any])
            state["shotCamera"] = nil
            state["keyframes"] = (state["keyframes"] as? [[String: Any]])?.map { keyframe in
                var keyframe = keyframe
                keyframe["shot"] = nil
                keyframe["cameraMoves"] = nil
                return keyframe
            }
            json["state"] = state
            try JSONSerialization.data(withJSONObject: json).write(to: file)

            await app.createProject()
            #expect(await app.openProject(project))
            let keyframes = app.animator.timeline.keyframes
            // The shot with a photo takes the photo's angle; the other gets the standard view.
            let shot = try #require(keyframes.first?.shot)
            let camera = app.workspace.captureCamera(for: shot)
            #expect(close(camera.position, headCamera.position, 1e-3))
            #expect(shot.lens == .normal)
            let standard = ShotCamera.standard(baseRadius: app.workspace.baseRadius, lens: app.captureLens,
                                               format: app.captureLook.format)
            #expect(keyframes.last?.shot.map { $0.matches(standard) } == true)
        }

        // MARK: Locks and the backdrop preference

        @Test func composingNeverUnlocksAnything() async throws {
            let app = try await makeApp()
            let character = try #require(app.characters.first)
            app.setObjectLocked(character.id, true)
            app.setSceneLocked(true)
            app.beginComposingShot()
            app.nudgeShot(pan: 10)
            app.updateSelectedShot()
            #expect(app.isSceneLocked)
            #expect(app.isObjectLocked(character.id))
            #expect(app.isProtected(character.id))
            // The camera still works while everything else is protected.
            #expect(app.savedShot == app.shotCamera)
            app.finishComposingShot()
            #expect(app.isSceneLocked && app.isObjectLocked(character.id))
        }

        // MARK: Backgrounds

        @Test func eachShotKeepsItsOwnBackground() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            let keyframes = app.animator.timeline.keyframes
            app.selectKeyframe(keyframes[0])
            app.beginComposingShot()
            // Shots from before backgrounds use the project's (the sky here).
            #expect(app.shotCamera.backdrop == nil)
            #expect(app.currentBackdrop.source == .sky)

            app.chooseBackdrop(.neutral(.charcoal))
            #expect(app.isShotChanged)
            app.updateSelectedShot()
            #expect(app.animator.timeline.keyframe(keyframes[0].id)?.shot?.backdrop?.source == .neutral(.charcoal))

            // Another shot keeps its own; coming back restores this one's.
            app.selectKeyframe(keyframes[1])
            #expect(app.currentBackdrop.source == .sky)
            app.selectKeyframe(keyframes[0])
            #expect(app.currentBackdrop.source == .neutral(.charcoal))

            // Revert and undo bring a changed background back, like the rest of the camera.
            app.chooseBackdrop(.neutral(.paper))
            app.revertShot()
            #expect(app.currentBackdrop.source == .neutral(.charcoal))
            app.chooseBackdrop(.neutral(.paper))
            app.undo()
            #expect(app.currentBackdrop.source == .neutral(.charcoal))
            app.finishComposingShot()
        }

        @Test func useMyViewAndResetKeepTheBackground() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            app.beginComposingShot()
            app.chooseBackdrop(.neutral(.gray))
            app.backdropZoom = 1.6
            let chosen = app.shotCamera.backdrop
            app.resetShotCamera()
            #expect(app.shotCamera.backdrop == chosen)
            app.useMyView()
            #expect(app.shotCamera.backdrop == chosen)
            app.finishComposingShot()
        }

        @Test func changingTheBackgroundRedrawsThePreviewRightAway() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            app.captureLook.isFilmGraded = false
            app.beginComposingShot()
            let skyKey = app.shotPreviewKey()
            await app.shotPreview.draw(try #require(app.shotPreviewFrame()))
            let sky = try #require(app.shotPreview.image?.cgImage)

            app.chooseBackdrop(.neutral(.charcoal))
            #expect(app.shotPreviewKey() != skyKey)
            await app.shotPreview.draw(try #require(app.shotPreviewFrame()))
            let charcoal = try #require(app.shotPreview.image?.cgImage)
            #expect(meanDifference(sky, charcoal) > 8)

            // Framing an image backdrop changes the picture too.
            app.chooseBackdrop(.sky)
            app.backdropZoom = 2.5
            app.backdropOffset = [1, 1]
            await app.shotPreview.draw(try #require(app.shotPreviewFrame()))
            let framed = try #require(app.shotPreview.image?.cgImage)
            #expect(meanDifference(sky, framed) > 1)
            app.finishComposingShot()
        }

        @Test func theLivePreviewCatchesUpWithRapidChanges() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            app.captureLook.isFilmGraded = false
            app.beginComposingShot()
            app.startShotPreview()
            defer { app.stopShotPreview() }
            // Many quick adjustments, faster than frames can be drawn.
            for step in 0..<12 {
                app.nudgeShot(pan: 3)
                if step % 3 == 0 { app.chooseBackdrop(step % 2 == 0 ? .neutral(.paper) : .sky) }
                try await Task.sleep(for: .milliseconds(5))
            }
            // It settles on the newest state: once it stops drawing, its picture is the current shot.
            var drawn = -1
            for _ in 0..<100 where drawn != app.shotPreview.framesDrawn {
                drawn = app.shotPreview.framesDrawn
                try await Task.sleep(for: .milliseconds(150))
            }
            #expect(app.shotPreview.framesDrawn >= 1)
            #expect(app.shotPreview.framesDrawn < 13, "It drew \(app.shotPreview.framesDrawn) frames for 12 changes")
            let live = try #require(app.shotPreview.image?.cgImage)
            let check = ShotPreviewController()
            await check.draw(try #require(app.shotPreviewFrame()))
            let current = try #require(check.image?.cgImage)
            #expect(meanDifference(live, current) < 1)
            // And with nothing changing, it doesn't keep drawing.
            let settled = app.shotPreview.framesDrawn
            try await Task.sleep(for: .milliseconds(300))
            #expect(app.shotPreview.framesDrawn == settled)
        }

        @Test func movingASubjectChangesWhatThePreviewWatches() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            let before = app.shotPreviewKey()
            #expect(app.shotPreviewKey() == before)
            let character = try #require(app.characters.first)
            let entity = try #require(app.workspace.object(withID: character.id))
            entity.position.x += 0.02
            #expect(app.shotPreviewKey() != before)
            // Lighting does too.
            let moved = app.shotPreviewKey()
            app.captureLighting = app.captureLighting == .night ? .studio : .night
            #expect(app.shotPreviewKey() != moved)
        }

        @Test func backgroundsAreSavedWithTheProject() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            let project = try #require(app.currentProject)
            let first = try #require(app.animator.timeline.keyframes.first)
            app.selectKeyframe(first)
            app.beginComposingShot()
            app.chooseBackdrop(.neutral(.paper))
            app.backdropZoom = 1.5
            app.finishComposingShot()
            #expect(app.saveNow())

            let reopened = AppModel()
            #expect(await reopened.openProject(project))
            let shot = try #require(reopened.animator.timeline.keyframe(first.id)?.shot)
            #expect(shot.backdrop?.source == .neutral(.paper))
            #expect(abs((shot.backdrop?.zoom ?? 0) - 1.5) < 1e-4)
        }

        @Test func aProjectsOldSingleBackdropCarriesOver() async throws {
            // Saved before shots chose their own: one backdrop image for the whole project.
            let app = try await makeApp()
            let project = try #require(app.currentProject)
            #expect(app.saveNow())
            var saved = try #require(try ProjectStore.load(project.id)).saved
            let fileID = UUID()
            saved.backdrop = .init(name: "Beach", source: .photos, fileID: fileID)
            saved.backdropImages = nil
            let context = try #require(CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(red: 0.9, green: 0.6, blue: 0.2, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
            try ProjectStore.save(project, project: saved, photos: [], backdropImages: [fileID: try #require(context.makeImage())])

            let reopened = AppModel()
            #expect(await reopened.openProject(project))
            await reopened.prepareBuiltInSky()
            // Its shots, which never chose a background, still show the old image...
            #expect(reopened.backdrops.projectDefault == .image(fileID))
            #expect(reopened.shotCamera.backdrop == nil)
            #expect(reopened.currentBackdrop.source == .image(fileID))
            #expect(reopened.backdrops.name(for: .image(fileID)) == "Beach")
            // ...and saving again keeps the image file and the choice.
            reopened.documentChanged()
            #expect(reopened.saveNow())
            let again = try #require(try ProjectStore.load(project.id))
            #expect(again.saved.backdrop?.fileID == fileID)
            #expect(again.backdropImages[fileID] != nil)
        }

        // MARK: Photos

        private func waitForPhoto(_ app: AppModel) async throws {
            for _ in 0..<300 where app.isCapturing {
                try await Task.sleep(for: .milliseconds(100))
            }
        }

        @Test func takingAPhotoUsesTheShotCameraAndSavesItToTheShot() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            let id = try #require(app.animator.selectedKeyframeID)
            app.beginComposingShot()
            app.nudgeShot(pan: -8)
            let composed = app.shotCamera
            app.startCapture()
            try await waitForPhoto(app)

            let photo = try #require(app.photos.primaryPhoto(for: id))
            #expect(photo.shot == composed)
            let camera = app.workspace.captureCamera(for: composed)
            #expect(photo.camera.map { close($0.position, camera.position) } == true)
            #expect(photo.look.format == composed.format)
            #expect(app.animator.timeline.keyframe(id)?.shot == composed)
            #expect(!app.isShotChanged)
            #expect(app.captureStatus == .attached(keyframeNumber: 1))
            app.finishComposingShot()
        }

        @Test func thePreviewMatchesThePhoto() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            app.captureLook.isFilmGraded = false
            let frame = try #require(app.shotPreviewFrame())
            await app.shotPreview.draw(frame)
            let preview = try #require(app.shotPreview.image?.cgImage)
            let size = ShotPreviewController.renderSize(for: app.shotCamera.format)
            #expect(preview.width == size.width && preview.height == size.height)

            let photo = try await CompositionRenderer().render(
                snapshot: CompositionRenderer.snapshot(of: app.workspace.baseAnchor),
                backdrop: try #require(app.renderBackdrop(for: app.shotCamera)),
                camera: app.workspace.captureCamera(for: app.shotCamera), lighting: app.captureLighting, look: app.captureLook,
                width: size.width, height: size.height)
            let difference = meanDifference(preview, photo)
            #expect(difference < 4, "Preview and photo differ by \(difference) per channel")

            // A different camera gives a clearly different picture, so the check means something.
            app.nudgeShot(pan: 40)
            await app.shotPreview.draw(try #require(app.shotPreviewFrame()))
            let turned = try #require(app.shotPreview.image?.cgImage)
            #expect(meanDifference(turned, photo) > difference + 4)
        }

        @Test func aNarrowFramePreviewsAsItsOwnShapeAndMatchesThePhoto() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            app.captureLook.isFilmGraded = false
            app.beginComposingShot()
            app.captureLook.format = .vertical
            app.chooseBackdrop(.neutral(.gray))
            await app.shotPreview.draw(try #require(app.shotPreviewFrame()))
            // Only the picture, in the frame's shape: no bars, nothing stretched.
            let preview = try #require(app.shotPreview.image?.cgImage)
            #expect(app.shotPreview.imageFormat == .vertical)
            #expect(abs(Float(preview.width) / Float(preview.height) - FrameFormat.vertical.aspect) < 0.01)

            let size = ShotPreviewController.renderSize(for: .vertical)
            let photo = try await CompositionRenderer().render(
                snapshot: CompositionRenderer.snapshot(of: app.workspace.baseAnchor),
                backdrop: try #require(app.renderBackdrop(for: app.shotCamera)),
                camera: app.workspace.captureCamera(for: app.shotCamera), lighting: app.captureLighting, look: app.captureLook,
                width: size.width, height: size.height)
            let picture = try #require(photo.cropping(to: FrameFormat.vertical.pictureRect(width: photo.width, height: photo.height)))
            #expect(meanDifference(preview, picture) < 4)
            app.finishComposingShot()
        }

        @Test func aPhotoUsesTheShotsBackgroundAndMatchesThePreview() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            let id = try #require(app.animator.selectedKeyframeID)
            app.captureLook.isFilmGraded = false
            app.beginComposingShot()
            app.chooseBackdrop(.neutral(.charcoal))
            await app.shotPreview.draw(try #require(app.shotPreviewFrame()))
            let preview = try #require(app.shotPreview.image?.cgImage)
            app.startCapture()
            try await waitForPhoto(app)

            let photo = try #require(app.photos.primaryPhoto(for: id))
            #expect(photo.shot?.backdrop?.source == .neutral(.charcoal))
            #expect(app.animator.timeline.keyframe(id)?.shot?.backdrop?.source == .neutral(.charcoal))
            let image = try #require(app.photos.image(for: photo)?.cgImage)
            #expect(meanDifference(preview, image) < 6)
            app.finishComposingShot()
        }

        @Test func theCameraAndItsGuidesNeverAppearInPhotos() async throws {
            let app = try await makeApp()
            await app.prepareBuiltInSky()
            app.captureLook.isFilmGraded = false
            // The camera lives outside the set: it's not in what photos copy.
            #expect(app.workspace.shotCameraRig.root.parent === app.workspace.root)
            let snapshot = CompositionRenderer.snapshot(of: app.workspace.baseAnchor)
            func containsCamera(_ entity: Entity) -> Bool {
                entity.components.has(ShotCameraGripComponent.self) || entity.name == "ShotCameraRig"
                    || entity.children.contains(where: containsCamera)
            }
            #expect(!containsCamera(snapshot))

            // Rendering with the camera shown (and parked in front of another camera's lens)
            // gives the same picture as with it hidden.
            let viewpoint = app.workspace.captureCamera(for: app.shotCamera)
            let backdrop = try #require(app.renderBackdrop(for: app.shotCamera))
            func render() async throws -> CGImage {
                try await CompositionRenderer().render(
                    snapshot: CompositionRenderer.snapshot(of: app.workspace.baseAnchor), backdrop: backdrop,
                    camera: viewpoint, lighting: app.captureLighting, look: app.captureLook, width: 320, height: 180)
            }
            app.workspace.shotCameraRig.setVisible(false)
            let hidden = try await render()
            var inFront = app.shotCamera
            inFront.setDistance(simd_distance(inFront.position, app.shotSubject) * 0.5, from: app.shotSubject)
            app.shotCamera = inFront
            app.workspace.shotCameraRig.setVisible(true)
            let shown = try await render()
            #expect(meanDifference(hidden, shown) < 0.5)
        }
    }
}

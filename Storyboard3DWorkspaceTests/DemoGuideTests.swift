//
//  DemoGuideTests.swift
//  Storyboard3DWorkspaceTests
//
//  The demo's guided moments: the opening playback, the viewer's shot with its target pose,
//  the ready-made photos, and finishing. Also quick poses, which every project has.
//

import CoreGraphics
import Foundation
import RealityKit
import Testing
@testable import Storyboard3DWorkspace

extension SharedStateTests {
    @MainActor
    @Suite(.serialized)
    struct DemoGuideTests {
        init() throws {
            let storage = FileManager.default.temporaryDirectory.appending(path: "DemoGuideTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
            ProjectStore.storageOverride = storage
            UserDefaults.standard.removeObject(forKey: AppModel.demoProjectKey)
        }

        private func makeDemo() async throws -> AppModel {
            let app = AppModel()
            #expect(await app.openDemo())
            return app
        }

        private func leo(in app: AppModel) throws -> (id: ObjectID, entity: Entity) {
            let id = try #require(app.objects.first { $0.name == "Leo" }).id
            return (id, try #require(app.workspace.object(withID: id)))
        }

        /// The demo, on the viewer's shot, ready to be posed.
        private func makePosingDemo() async throws -> AppModel {
            let app = try await makeDemo()
            app.setDemoStage(.pose)
            let yours = try #require(app.demoYourShot)
            app.selectKeyframe(yours.keyframe)
            #expect(app.isPosingDemoShot)
            return app
        }

        private func solidImage() -> CGImage {
            let context = CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
            return context.makeImage()!
        }

        // MARK: Match

        @Test func poseMatchScoresExactCloseAndFarPoses() {
            let crouch = PosePreset.crouching.pose
            #expect(AppModel.poseMatch(crouch, yawDegrees: -90, to: crouch, yawDegrees: -90) == 1)
            #expect(AppModel.poseMatch(.neutral, yawDegrees: -90, to: crouch, yawDegrees: -90) < 0.3)
            #expect(AppModel.poseMatch(PosePreset.waving.pose, yawDegrees: -90, to: crouch, yawDegrees: -90) < 0.3)

            // A few degrees off on a couple of joints still counts as a match.
            var close = crouch
            close[.leftKnee].bend += 8
            close[.spine].bend -= 6
            #expect(AppModel.poseMatch(close, yawDegrees: -85, to: crouch, yawDegrees: -90) >= AppModel.poseMatchThreshold)

            // Facing the wrong way costs, and the angle wraps around.
            #expect(AppModel.poseMatch(crouch, yawDegrees: 90, to: crouch, yawDegrees: -90) < AppModel.poseMatchThreshold)
            #expect(AppModel.poseMatch(crouch, yawDegrees: 270, to: crouch, yawDegrees: -90) == 1)
        }

        // MARK: Prepared

        @Test func demoLeavesTheLastShotForTheViewer() async throws {
            let app = try await makeDemo()
            #expect(app.demoStage == .intro)
            let keyframes = app.animator.timeline.keyframes
            let yours = try #require(app.demoYourShot)
            #expect(yours.keyframe.id == keyframes.last?.id)
            #expect(app.isDemoYourShot(yours.keyframe.id))
            #expect(!app.isDemoYourShot(keyframes[0].id))

            // Leo stands in the viewer's shot, so there's something to do.
            let leo = try leo(in: app)
            #expect(yours.characterID == leo.id)
            // (His head may be turned toward Ava; his body is upright.)
            let standing = try #require(yours.keyframe.characterPoses[leo.id])
            #expect([Joint.spine, .leftHip, .rightHip, .leftKnee, .rightKnee].allSatisfy { standing[$0].isZero })
            #expect(AppModel.poseMatch(.neutral, yawDegrees: -90, to: yours.spec.target.pose.pose,
                                       yawDegrees: yours.spec.target.yawDegrees) < AppModel.poseMatchThreshold)
        }

        @Test func otherProjectsHaveNoDemoGuide() async throws {
            let app = try await makeDemo()
            #expect(await app.createProject(from: .backyard))
            #expect(app.demoStage == nil)
            #expect(app.demoYourShot == nil)
            #expect(app.demoPoseMatch == nil)
        }

        @Test func stageIsRememberedUntilStartedOver() async throws {
            let app = try await makeDemo()
            app.setDemoStage(.photo)

            let again = AppModel()
            #expect(await again.openDemo())
            #expect(again.demoStage == .photo)

            #expect(await again.openDemo(fresh: true))
            #expect(again.demoStage == .intro)
        }

        // MARK: Posing

        @Test func matchingTheTargetSnapsAndSavesTheShot() async throws {
            let app = try await makePosingDemo()
            let leo = try leo(in: app)
            let yours = try #require(app.demoYourShot)
            #expect((app.demoPoseMatch ?? 1) < AppModel.poseMatchThreshold)

            // Nudge him off his mark: the snap puts him exactly on it.
            leo.entity.position.x += 0.004
            app.selectObject(leo.id)
            app.applyPreset(.crouching)
            #expect(app.demoStage == .photo)
            #expect(abs(leo.entity.position.x - yours.spec.target.x) < 0.0001)
            #expect(app.poseEditor.pose(of: leo.entity)?.matches(PosePreset.crouching.pose) == true)

            // Saved into the viewer's shot.
            app.finishSceneEdit()
            let saved = try #require(app.animator.timeline.keyframe(yours.keyframe.id))
            #expect(saved.characterPoses[leo.id]?.matches(PosePreset.crouching.pose) == true)
            // No longer waiting to be posed, so the outline and readout are gone.
            #expect(app.demoPoseMatch == nil)
        }

        @Test func aWrongPoseDoesNotSnap() async throws {
            let app = try await makePosingDemo()
            let leo = try leo(in: app)
            app.selectObject(leo.id)
            app.applyPreset(.waving)
            #expect(app.demoStage == .pose)
            #expect((app.demoPoseMatch ?? 1) < AppModel.poseMatchThreshold)
        }

        @Test func aLockedCharacterNeverSnaps() async throws {
            let app = try await makePosingDemo()
            let leo = try leo(in: app)
            app.setObjectLocked(leo.id, true)
            app.poseEditor.setPose(PosePreset.crouching.pose, on: leo.entity)
            app.checkDemoPoseMatch()
            #expect(app.demoStage == .pose)
        }

        @Test func targetOnlyShowsOnTheViewersShotInTheWorkspace() async throws {
            let app = try await makePosingDemo()
            #expect(app.demoPoseTarget == nil)
            app.immersiveSpaceState = .open
            let target = try #require(app.demoPoseTarget)
            #expect(target.pose.matches(PosePreset.crouching.pose))

            app.selectKeyframe(app.animator.timeline.keyframes[0])
            #expect(app.demoPoseTarget == nil)
            #expect(app.demoPoseMatch == nil)
            app.immersiveSpaceState = .closed
        }

        // MARK: Intro and photos

        @Test func introPlaysThenShowsTheViewersShotWithPhotos() async throws {
            let app = try await makeDemo()
            app.playDemoIntro()
            #expect(app.animator.isPlaying)
            await app.demoIntroTask?.value
            // The task finishes by rendering the photos; wait for any still going.
            while app.isPreparingDemoPhotos { try await Task.sleep(for: .milliseconds(50)) }

            #expect(app.demoStage == .pose)
            let keyframes = app.animator.timeline.keyframes
            let yours = try #require(app.demoYourShot)
            #expect(app.animator.selectedKeyframeID == yours.keyframe.id)
            for keyframe in keyframes where keyframe.id != yours.keyframe.id {
                let photo = app.photos.primaryPhoto(for: keyframe.id)
                #expect(photo != nil)
                #expect(photo?.camera != nil)
            }
            #expect(app.photos.primaryPhoto(for: yours.keyframe.id) == nil)
            // Undo doesn't take the prepared photos away.
            #expect(!app.canUndo)
        }

        @Test func setReadyOnlyPlaysTheIntroTheFirstTime() async throws {
            let app = try await makeDemo()
            app.immersiveSpaceState = .open
            app.confirmBase()
            app.setDemoStage(.pose)
            app.demoSetIsReady()
            #expect(!app.animator.isPlaying)

            app.setDemoStage(.intro)
            app.demoSetIsReady()
            #expect(app.animator.isPlaying)
            app.animator.pause()
            app.demoIntroTask?.cancel()
            app.immersiveSpaceState = .closed
        }

        @Test func baseCameraFramesTheSetWhereverTheBaseIs() async throws {
            let app = try await makeDemo()
            let angle = try #require(StarterScene.walkHome.photoAngles[0])
            let before = app.workspace.baseCamera(eye: angle.eye, target: angle.target, lens: angle.lens)
            app.workspace.baseAnchor.position += [1, 0, -2]
            let after = app.workspace.baseCamera(eye: angle.eye, target: angle.target, lens: angle.lens)
            #expect(simd_distance(after.position - before.position, [1, 0, -2]) < 0.0001)
            // Looking at the set: the base is in front of the camera.
            let forward = after.orientation.act([0, 0, -1])
            let toBase = simd_normalize(app.workspace.baseAnchor.position(relativeTo: nil) - after.position)
            #expect(simd_dot(forward, toBase) > 0.9)
        }

        // MARK: Finish

        @Test func finishingOnceRequestsTheFilmOnce() async throws {
            let app = try await makeDemo()
            app.setDemoStage(.photo)
            let keyframes = app.animator.timeline.keyframes
            for keyframe in keyframes.dropLast() {
                let photo = try #require(app.photos.add(solidImage(), lens: .standard, keyframe: keyframe.id))
                app.photos.setPrimary(photo)
            }
            app.demoPhotoTaken()
            #expect(app.demoStage == .photo)

            let last = try #require(app.photos.add(solidImage(), lens: .standard, keyframe: keyframes.last!.id))
            app.photos.setPrimary(last)
            app.demoPhotoTaken()
            #expect(app.demoStage == .finished)
            try await Task.sleep(for: .seconds(1.8))
            #expect(app.finishedFilmRequest == 1)

            // A retake later doesn't present it again.
            app.demoPhotoTaken()
            try await Task.sleep(for: .seconds(1.8))
            #expect(app.finishedFilmRequest == 1)
            #expect(!app.isDemoYourShot(keyframes.last!.id))
        }

        // MARK: Quick poses

        @Test func quickPosesWorkInAnyProject() async throws {
            let app = AppModel()
            #expect(await app.createProject())
            app.placeCharacter(.mannequin)
            let id = try #require(app.selectedObjectID)
            let entity = try #require(app.workspace.object(withID: id))
            for preset in QuickPoseRow.presets {
                app.applyPreset(preset)
                #expect(app.poseEditor.pose(of: entity)?.matches(preset.pose) == true)
            }
            #expect(app.demoStage == nil)
        }

        @Test func playbackFollowsTheShotOnScreen() async throws {
            let app = try await makeDemo()
            let keyframes = app.animator.timeline.keyframes
            app.scrubTimeline(to: keyframes[1].time + 0.1, snapTolerance: 0)
            #expect(app.animator.playingKeyframeID == keyframes[1].id)
            app.scrubTimeline(to: keyframes[2].time, snapTolerance: 0)
            #expect(app.animator.playingKeyframeID == keyframes[2].id)
        }
    }
}

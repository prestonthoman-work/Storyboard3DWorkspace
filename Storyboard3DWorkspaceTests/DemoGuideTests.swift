//
//  DemoGuideTests.swift
//  Storyboard3DWorkspaceTests
//
//  The demo's guided moments: the opening playback, the ready-made photos, the activity
//  (add a shot, make Ava wave in it, take its photo), and finishing. Also quick poses,
//  which every project has.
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

        /// The demo after its scene has played: the activity is waiting on step 1.
        private func makeActivityDemo() async throws -> AppModel {
            let app = try await makeDemo()
            app.setDemoStage(.activity)
            #expect(app.demoStep == .addShot)
            return app
        }

        private func ava(in app: AppModel) throws -> (id: ObjectID, entity: Entity) {
            let id = try #require(app.objects.first { $0.name == "Ava" }).id
            return (id, try #require(app.workspace.object(withID: id)))
        }

        private func solidImage() -> CGImage {
            let context = CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
            return context.makeImage()!
        }

        private func givePhoto(to id: Keyframe.ID, in app: AppModel) throws {
            let photo = try #require(app.photos.add(solidImage(), lens: .standard, keyframe: id))
            app.photos.setPrimary(photo)
        }

        // MARK: Prepared

        @Test func demoComesWithFourFinishedShots() async throws {
            let app = try await makeDemo()
            #expect(app.demoStage == .intro)
            #expect(app.demoStep == .addShot)  // the scene plays first, but a shot added meanwhile counts
            #expect(app.demoShotIDs == app.animator.timeline.keyframes.map(\.id))
            // Shot 4 is finished like the others: Leo crouches to catch Ava, and it has a camera.
            let leo = try #require(app.objects.first { $0.name == "Leo" }).id
            let last = try #require(app.animator.timeline.keyframes.last)
            // (His head stays turned toward Ava, so compare the body.)
            let pose = try #require(last.characterPoses[leo])
            let crouch = PosePreset.crouching.pose
            for joint in [Joint.spine, .leftHip, .rightHip, .leftKnee, .rightKnee] {
                #expect(pose[joint].bend == crouch[joint].bend && pose[joint].twist == crouch[joint].twist
                        && pose[joint].side == crouch[joint].side)
            }
            #expect(StarterScene.walkHome.photoAngles.keys.sorted() == [0, 1, 2, 3])
        }

        @Test func otherProjectsHaveNoDemoGuide() async throws {
            let app = try await makeDemo()
            #expect(await app.createProject(from: .backyard))
            #expect(app.demoStage == nil)
            #expect(app.demoStep == nil)
            #expect(app.demoActivity == nil)
        }

        @Test func stageIsRememberedUntilStartedOver() async throws {
            let app = try await makeDemo()
            app.setDemoStage(.activity)

            let again = AppModel()
            #expect(await again.openDemo())
            #expect(again.demoStage == .activity)

            #expect(await again.openDemo(fresh: true))
            #expect(again.demoStage == .intro)
        }

        @Test func stagesSavedByTheOldActivityPickUpAtTheNewOne() {
            #expect(AppModel.DemoStage(stored: "pose") == .activity)
            #expect(AppModel.DemoStage(stored: "photo") == .activity)
            #expect(AppModel.DemoStage(stored: "finished") == .finished)
            #expect(AppModel.DemoStage(stored: "nonsense") == .intro)
        }

        // MARK: The activity

        @Test func theThreeStepsInOrder() async throws {
            let app = try await makeActivityDemo()
            let ownShots = app.animator.timeline.keyframes.map(\.id)

            // 1. Add a shot: it goes after the last panel, its boxes left blank for the viewer.
            app.demoAddShot()
            let shot = try #require(app.demoNewShot)
            #expect(app.animator.timeline.keyframes.last?.id == shot.id)
            #expect(app.animator.timeline.keyframes.count == ownShots.count + 1)
            #expect(app.animator.selectedKeyframeID == shot.id)
            #expect(shot.dialogue.isEmpty && shot.action.isEmpty && shot.note.isEmpty)
            #expect(app.isDemoYourShot(shot.id))
            #expect(app.demoStep == .pose)

            // 2. One tap: Ava waves, saved into the new shot (and only that shot).
            app.demoPoseCharacter()
            let ava = try ava(in: app)
            #expect(app.poseEditor.pose(of: ava.entity)?.matches(PosePreset.waving.pose) == true)
            let saved = try #require(app.animator.timeline.keyframe(shot.id))
            #expect(saved.characterPoses[ava.id]?.matches(PosePreset.waving.pose) == true)
            let shot4 = try #require(app.animator.timeline.keyframe(ownShots[3]))
            #expect(shot4.characterPoses[ava.id]?.matches(PosePreset.waving.pose) == false)
            #expect(app.demoStep == .photo)

            // 3. The camera opens on the new shot.
            app.demoTakePhoto()
            #expect(app.isTakingPhoto)
            #expect(app.captureTarget?.keyframe.id == shot.id)
            app.finishTakingPhoto()
        }

        @Test func theStoryboardsOwnAddShotCountsToo() async throws {
            let app = try await makeActivityDemo()
            app.addKeyframe()
            _ = try #require(app.demoNewShot)
            #expect(app.demoStep == .pose)
        }

        @Test func aDemoThatForgotItsShotsStillCountsTheNewOne() async throws {
            let app = try await makeActivityDemo()
            app.addKeyframe()
            let added = try #require(app.demoNewShot).id
            // As an older build could leave it: the demo's own shots remembered as nothing.
            let id = try #require(app.currentProject?.id)
            UserDefaults.standard.set([String](), forKey: AppModel.demoShotsKey(id))
            app.refreshDemoStage()
            #expect(app.demoShotIDs.count == 4)
            #expect(app.demoNewShot?.id == added)
            #expect(app.demoStep == .pose)
        }

        @Test func addingAShotWhileTheSceneFirstPlaysCountsRightAway() async throws {
            let app = try await makeDemo()
            #expect(app.demoStage == .intro)
            app.playDemoIntro()
            app.addKeyframe()
            #expect(app.demoStage == .activity)
            let shot = try #require(app.demoNewShot)
            #expect(app.animator.timeline.label(of: shot.id)?.panel == 5)
            #expect(app.demoStep == .pose)
        }

        @Test func demoOpensWithItsPhotosOnPanelFour() async throws {
            let app = try await makeDemo()
            let keyframes = app.animator.timeline.keyframes
            #expect(keyframes.count == 4)
            for keyframe in keyframes {
                #expect(app.photos.primaryPhoto(for: keyframe.id)?.camera != nil)
            }
            #expect(app.animator.selectedKeyframeID == keyframes.last?.id)
            #expect(app.demoNewPanelNumber == 5)
            // The prepared photos aren't an edit to undo, and they don't start the activity early.
            #expect(!app.canUndo)
            #expect(app.demoStage == .intro)
        }

        @Test func theNewShotIsPanelFiveFromAnyPanel() async throws {
            let app = try await makeActivityDemo()
            app.selectKeyframe(app.animator.timeline.keyframes[0])
            app.addKeyframe()
            let shot = try #require(app.demoNewShot)
            #expect(app.animator.timeline.keyframes.last?.id == shot.id)
            #expect(app.animator.timeline.label(of: shot.id)?.panel == 5)
            #expect(app.demoNewPanelNumber == 5)
            // Once the activity's step is done, Add Shot works as usual again: after the selected shot.
            app.selectKeyframe(app.animator.timeline.keyframes[0])
            app.addKeyframe()
            #expect(app.animator.timeline.keyframes[1].id == app.animator.selectedKeyframeID)
        }

        @Test func pickingTheCharacterChecksOffPartOfStepTwo() async throws {
            let app = try await makeActivityDemo()
            app.demoAddShot()
            #expect(!app.isDemoCharacterSelected)
            app.selectObject(try ava(in: app).id)
            #expect(app.isDemoCharacterSelected)
            #expect(app.demoStep == .pose)
            app.applyPreset(.waving)
            #expect(app.demoStep == .photo)
        }

        @Test func aWavePosedByHandCounts() async throws {
            let app = try await makeActivityDemo()
            app.demoAddShot()
            let ava = try ava(in: app)
            app.selectObject(ava.id)
            // Not the preset exactly: the arm a bit lower, the elbow less bent, a relaxed hand.
            let byHand = CharacterPose([.leftShoulder: .init(twist: -60, side: 80), .leftElbow: .init(bend: 70)])
            #expect(!byHand.matches(PosePreset.waving.pose))
            app.workspace.setCharacterPose(byHand, on: ava.entity)
            app.poseEditor.poseChanged()
            #expect(app.demoStep == .photo)
        }

        @Test func onlyARaisedHandReadsAsAWave() {
            #expect(PosePreset.waving.pose.hasHandRaised)
            for preset in PosePreset.allCases where preset != .waving {
                #expect(!preset.pose.hasHandRaised, "\(preset.name) shouldn't count as a wave")
            }
        }

        @Test func aDifferentPoseDoesNotCount() async throws {
            let app = try await makeActivityDemo()
            app.demoAddShot()
            let ava = try ava(in: app)
            app.selectObject(ava.id)
            app.applyPreset(.pointing)
            #expect(app.demoStep == .pose)
            app.applyPreset(.waving)
            #expect(app.demoStep == .photo)
        }

        @Test func deletingTheNewShotGoesBackToStepOne() async throws {
            let app = try await makeActivityDemo()
            app.demoAddShot()
            app.demoPoseCharacter()
            #expect(app.demoStep == .photo)
            app.deleteKeyframe(try #require(app.demoNewShot).id)
            #expect(app.demoNewShot == nil)
            #expect(app.demoStep == .addShot)
            #expect(app.demoStage == .activity)
        }

        @Test func progressIsRememberedWhenTheDemoReopens() async throws {
            let app = try await makeActivityDemo()
            app.demoAddShot()
            app.demoPoseCharacter()
            let shot = try #require(app.demoNewShot).id
            #expect(app.saveNow())

            let again = AppModel()
            #expect(await again.openDemo())
            #expect(again.demoNewShot?.id == shot)
            #expect(again.demoStep == .photo)
        }

        @Test func deletingADemoShotDoesNotLookLikeANewOne() async throws {
            let app = try await makeActivityDemo()
            app.deleteKeyframe(app.animator.timeline.keyframes[0].id)
            #expect(app.demoNewShot == nil)
            #expect(app.demoStep == .addShot)
        }

        @Test func readyMadePhotosSkipDeletedShotsAndTheViewersShot() async throws {
            let app = try await makeActivityDemo()
            app.deleteKeyframe(app.animator.timeline.keyframes[1].id)
            app.demoAddShot()
            await app.prepareDemoPhotos()
            let shot = try #require(app.demoNewShot)
            #expect(app.photos.primaryPhoto(for: shot.id) == nil)
            for keyframe in app.animator.timeline.keyframes where keyframe.id != shot.id {
                #expect(app.photos.primaryPhoto(for: keyframe.id) != nil)
            }
        }

        // MARK: Intro and photos

        @Test func introPlaysThenStartsTheActivityWithPhotos() async throws {
            let app = try await makeDemo()
            app.playDemoIntro()
            #expect(app.animator.isPlaying)
            await app.demoIntroTask?.value
            // The task finishes by rendering the photos; wait for any still going.
            while app.isPreparingDemoPhotos { try await Task.sleep(for: .milliseconds(50)) }

            #expect(app.demoStage == .activity)
            #expect(app.demoStep == .addShot)
            let keyframes = app.animator.timeline.keyframes
            // Resting on the last shot, which the new shot will follow on from.
            #expect(app.animator.selectedKeyframeID == keyframes.last?.id)
            for keyframe in keyframes {
                let photo = app.photos.primaryPhoto(for: keyframe.id)
                #expect(photo != nil)
                #expect(photo?.camera != nil)
            }
            // Every prepared photo in doesn't finish the demo: the viewer's shot is still to come.
            #expect(app.demoStage == .activity)
            // Undo doesn't take the prepared photos away.
            #expect(!app.canUndo)
        }

        @Test func setReadyOnlyPlaysTheIntroTheFirstTime() async throws {
            let app = try await makeDemo()
            app.immersiveSpaceState = .open
            app.confirmBase()
            app.setDemoStage(.activity)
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

        @Test func theViewersPhotoFinishesTheDemoOnce() async throws {
            let app = try await makeActivityDemo()
            let ownShots = app.animator.timeline.keyframes.map(\.id)
            for id in ownShots { try givePhoto(to: id, in: app) }
            app.demoPhotoTaken()
            #expect(app.demoStage == .activity)    // no shot of their own yet

            app.demoAddShot()
            app.demoPoseCharacter()
            let shot = try #require(app.demoNewShot)
            try givePhoto(to: shot.id, in: app)
            app.demoPhotoTaken()
            #expect(app.demoStage == .finished)
            #expect(app.demoStep == nil)
            try await Task.sleep(for: .seconds(1.8))
            #expect(app.finishedFilmRequest == 1)

            // A retake later doesn't present it again.
            app.demoPhotoTaken()
            try await Task.sleep(for: .seconds(1.8))
            #expect(app.finishedFilmRequest == 1)
            #expect(!app.isDemoYourShot(shot.id))
        }

        @Test func waitsForTheReadyMadePhotosBeforeFinishing() async throws {
            let app = try await makeActivityDemo()
            // One of the demo's own photos is missing (as in a demo from before they came ready).
            let first = try #require(app.photos.primaryPhoto(for: app.animator.timeline.keyframes[0].id))
            app.photos.delete(first)
            app.demoAddShot()
            try givePhoto(to: try #require(app.demoNewShot).id, in: app)
            app.demoPhotoTaken()
            // The demo's own shots are still without photos, so the film would be incomplete.
            #expect(app.demoStage == .activity)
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

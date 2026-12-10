//
//  DemoExperienceTests.swift
//  Storyboard3DWorkspaceTests
//
//  The simplified demo flow: the prepared scene, Customize, Take Photo, scene and object
//  locks, and the rotation dials.
//

import Foundation
import RealityKit
import Testing
@testable import Storyboard3DWorkspace

extension SharedStateTests {
    @MainActor
    @Suite(.serialized)
    struct DemoExperienceTests {
        let storage: URL

        init() throws {
            storage = FileManager.default.temporaryDirectory.appending(path: "DemoExperienceTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
            ProjectStore.storageOverride = storage
            UserDefaults.standard.removeObject(forKey: AppModel.demoProjectKey)
        }

        private func makeDemo() async throws -> AppModel {
            let app = AppModel()
            #expect(await app.openDemo())
            _ = try #require(app.currentProject)
            return app
        }

        private func id(named name: String, in app: AppModel) throws -> ObjectID {
            try #require(app.objects.first { $0.name == name }).id
        }

        // MARK: Prepared scene

        @Test func demoOpensPreparedAndExplorable() async throws {
            let app = try await makeDemo()
            #expect(app.currentProject?.name == StarterScene.walkHome.name)
            #expect(!app.isCustomizing)
            #expect(!app.canUndo)

            let keyframes = app.animator.timeline.keyframes
            #expect(keyframes.count == StarterScene.walkHome.shots.count)
            #expect(keyframes.allSatisfy { !$0.note.isEmpty && $0.shotType != nil })
            // It rests on the last panel, which the viewer's own panel will follow.
            #expect(app.animator.selectedKeyframeID == keyframes.last?.id)

            let leo = try id(named: "Leo", in: app)
            let ava = try id(named: "Ava", in: app)
            #expect(app.lookTargets[leo] == ava)
            #expect(app.animator.walkers.contains(ava))

            // The props are locked; the characters are free to pose.
            #expect(!app.isObjectLocked(leo))
            #expect(!app.isObjectLocked(ava))
            let props = app.objects.filter { $0.id != leo && $0.id != ava }
            #expect(!props.isEmpty)
            #expect(props.allSatisfy { app.isObjectLocked($0.id) })
            #expect(!app.isSceneLocked)
        }

        @Test func selectingAShotRestoresItsPoses() async throws {
            let app = try await makeDemo()
            let ava = try id(named: "Ava", in: app)
            let entity = try #require(app.workspace.object(withID: ava))
            let keyframes = app.animator.timeline.keyframes

            app.selectKeyframe(keyframes[2])
            let third = entity.position
            app.selectKeyframe(keyframes[0])
            let first = entity.position
            #expect(simd_distance(first, third) > 0.05)

            app.selectKeyframe(keyframes[2])
            #expect(simd_distance(entity.position, third) < 0.001)
        }

        @Test func demoIsReusedUntilStartedOver() async throws {
            let app = try await makeDemo()
            let original = try #require(app.currentProject?.id)
            app.toggleSelectedObjectLock()

            let again = AppModel()
            #expect(await again.openDemo())
            #expect(again.currentProject?.id == original)

            #expect(await again.openDemo(fresh: true))
            let fresh = try #require(again.currentProject?.id)
            #expect(fresh != original)
            #expect(again.demoProject?.id == fresh)
            #expect(!again.projects.contains { $0.id == original })
        }

        // MARK: Customize

        @Test func showInPanelEntersCustomize() async throws {
            let app = try await makeDemo()
            app.selectObject(try id(named: "Leo", in: app))
            #expect(!app.isCustomizing)
            app.showSelectedObjectInPanel()
            #expect(app.isCustomizing)
            #expect(app.customizeSection == .objects)
        }

        // MARK: Compose Shot

        @Test func composeShotPicksTheNearestShotAndShowsTheShotCamera() async throws {
            let app = try await makeDemo()
            app.immersiveSpaceState = .open
            let keyframes = app.animator.timeline.keyframes
            app.selectKeyframe(keyframes[1])
            app.animator.scrub(to: keyframes[1].time + 0.1)
            #expect(app.animator.selectedKeyframeID == nil)

            app.beginComposingShot()
            #expect(app.isComposingShot)
            #expect(app.isShotCameraVisible)
            #expect(app.workspace.shotCameraRig.isVisible)
            #expect(app.animator.selectedKeyframeID == keyframes[1].id)

            app.finishComposingShot()
            #expect(!app.isComposingShot)
            #expect(!app.isShotCameraVisible)
            #expect(!app.workspace.shotCameraRig.isVisible)
        }

        // MARK: Locks

        @Test func sceneLockProtectsEditsButNotExploring() async throws {
            let app = try await makeDemo()
            let leo = try id(named: "Leo", in: app)
            let count = app.objects.count
            app.setSceneLocked(true)

            app.selectObject(leo)
            #expect(app.selectedObjectID == leo)
            #expect(app.isSelectedObjectProtected)
            app.deleteSelectedObject()
            app.duplicateSelectedObject()
            app.placeCatalogObject(.rock)
            #expect(app.objects.count == count)
            #expect(!app.canAddObjects)

            // Grabbing does nothing: the object has no manipulation while locked.
            let entity = try #require(app.workspace.object(withID: leo))
            #expect(entity.components[ManipulationComponent.self] == nil)
            #expect(entity.components[InputTargetComponent.self] != nil)

            // Shots, playback and the turntable still work.
            let keyframes = app.animator.timeline.keyframes
            app.selectKeyframe(keyframes[3])
            #expect(app.animator.selectedKeyframeID == keyframes[3].id)
            app.animator.play()
            #expect(app.animator.isPlaying)
            app.animator.pause()
            let before = app.workspace.baseSpin
            app.workspace.setBaseSpin(before + .pi / 2)
            #expect(abs(app.workspace.baseSpin - before - .pi / 2) < 0.001)

            app.setSceneLocked(false)
            #expect(!app.isSelectedObjectProtected)
            #expect(entity.components[ManipulationComponent.self] != nil)
        }

        @Test func objectLocksSurviveTheSceneLock() async throws {
            let app = try await makeDemo()
            let leo = try id(named: "Leo", in: app)
            let ava = try id(named: "Ava", in: app)
            app.setObjectLocked(leo, true)
            app.setSceneLocked(true)
            #expect(app.isProtected(ava))
            app.setSceneLocked(false)
            #expect(app.isObjectLocked(leo))
            #expect(app.isProtected(leo))
            #expect(!app.isProtected(ava))
        }

        @Test func locksAreSavedButNotUndone() async throws {
            let app = try await makeDemo()
            let leo = try id(named: "Leo", in: app)
            let info = try #require(app.demoProject)

            app.setObjectLocked(leo, true)
            app.setSceneLocked(true)
            #expect(!app.canUndo)
            #expect(app.saveNow())

            let reopened = AppModel()
            #expect(await reopened.openProject(info))
            #expect(reopened.isSceneLocked)
            #expect(reopened.isObjectLocked(leo))
            #expect(reopened.workspace.object(withID: leo)?.components[ManipulationComponent.self] == nil)
        }

        @Test func undoDoesNotUnlock() async throws {
            let app = try await makeDemo()
            let ava = try id(named: "Ava", in: app)
            app.isCustomizing = true
            app.selectObject(ava)
            app.recolorSelectedObject("green")
            #expect(app.canUndo)
            app.setObjectLocked(ava, true)
            app.undo()
            #expect(app.isObjectLocked(ava))
        }

        @Test func lockedObjectsRefuseEditsAndCopiesStartUnlocked() async throws {
            let app = try await makeDemo()
            app.isCustomizing = true
            let ava = try id(named: "Ava", in: app)
            app.selectObject(ava)
            app.setObjectLocked(ava, true)
            let color = app.selectedObject?.recipe.colorName
            app.recolorSelectedObject("green")
            #expect(app.selectedObject?.recipe.colorName == color)
            let nudges = app.lockNudge
            app.deleteSelectedObject()
            #expect(app.objects.contains { $0.id == ava })
            #expect(app.lockNudge > nudges)

            app.duplicateSelectedObject()
            let copy = try #require(app.selectedObjectID)
            #expect(copy != ava)
            #expect(!app.isObjectLocked(copy))
            #expect(app.workspace.object(withID: copy)?.components[LockedObjectComponent.self] == nil)
        }

        // MARK: Dials

        @Test func dialDegreesWrapToWholeDegrees() {
            #expect(AppModel.dialDegrees(0) == 0)
            #expect(AppModel.dialDegrees(.pi / 2) == 90)
            #expect(AppModel.dialDegrees(-.pi / 2) == 270)
            #expect(AppModel.dialDegrees(2 * .pi) == 0)
            #expect(AppModel.dialDegrees(-0.0001) == 0)
        }

        @Test func dialLabelsMatchTheTurnThatBringsThemToThePointer() {
            #expect(RotationDial.label(forMarkAt: 0) == "0°")
            // A mark at +90° reaches the front after turning -90°, which reads 270°.
            #expect(RotationDial.label(forMarkAt: .pi / 2) == "270°")
            #expect(RotationDial.label(forMarkAt: -.pi / 2) == "90°")
            #expect(RotationDial.label(forMarkAt: .pi) == "180°")
        }

        @Test func poseStudioReadsItsTurn() async throws {
            let app = try await makeDemo()
            app.turnPoseStudio(to: .pi / 4)
            #expect(app.poseStudioAngle == 45)
            #expect(app.hasTurnedPoseStudio)
        }

        @Test func baseDialFollowsTheSpin() async throws {
            let app = try await makeDemo()
            let start = app.workspace.baseDialDegrees
            app.workspace.setBaseSpin(app.workspace.baseSpin + .pi / 2)
            let turned = app.workspace.baseDialDegrees
            #expect((turned - start + 360).truncatingRemainder(dividingBy: 360) == 90)
        }

        @Test func rimHasAGrabbableGrip() async throws {
            let app = try await makeDemo()
            let grip = app.workspace.rim.grip
            #expect(grip.components[CollisionComponent.self] != nil)
            #expect(grip.components[InputTargetComponent.self] != nil)
        }
    }
}

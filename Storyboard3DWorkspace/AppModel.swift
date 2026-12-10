//
//  AppModel.swift
//  Storyboard3DWorkspace
//
//  Created by Preston Thoman on 11/4/26.
//

import SwiftUI
import RealityKit
import UIKit

/// Maintains app-wide state
@MainActor
@Observable
class AppModel {
    let immersiveSpaceID = "ImmersiveSpace"
    enum ImmersiveSpaceState {
        case closed
        case inTransition
        case open
    }
    var immersiveSpaceState = ImmersiveSpaceState.closed {
        didSet { capture.isSpaceOpen = immersiveSpaceState == .open }
    }

    // MARK: Modes

    /// Customize: the detailed editing tools (the set's surface, size and backdrop, adding
    /// objects, colors and proportions). Off when a project opens, so the workspace starts on
    /// what matters most: exploring the set, posing characters, the timeline, and photos.
    /// Customizing never unlocks anything; locks are separate.
    var isCustomizing = false

    /// The two pages of Customize.
    enum CustomizeSection: Hashable {
        case set, objects
    }

    var customizeSection: CustomizeSection = .objects

    /// Composing a shot: the shot camera is out in the set with its guides, the panel shows its
    /// live preview and controls, and Take Photo photographs it. Started by Compose Shot, ended
    /// by Done (or by leaving the workspace).
    private(set) var isComposingShot = false

    /// Compose Shot: brings out the shot camera for the selected shot. If the playhead is
    /// between shots (or playing), the nearest shot is chosen first, so the photo always has a
    /// shot to go to.
    func beginComposingShot() {
        animator.pause()
        if animator.selectedKeyframeID == nil, let nearest = animator.timeline.keyframes.min(by: {
            abs($0.time - animator.playhead) < abs($1.time - animator.playhead)
        }) {
            selectKeyframe(nearest)
        }
        shotCameraNotice = nil
        isComposingShot = true
        refreshShotCameraPresentation()
    }

    /// Done: saves a changed composition into the selected shot and puts the camera away. A
    /// countdown is cancelled; a photo that's already developing finishes and is kept.
    func finishComposingShot() {
        cancelCapture()
        if isShotChanged { updateSelectedShot() }
        isComposingShot = false
        shotCameraNotice = nil
        refreshShotCameraPresentation()
    }

    /// The launch logo plays once each time the app is opened, not each time the projects
    /// screen comes back.
    var hasPlayedLaunchLogo = false

    /// Faint ghosts of the previous keyframe while editing one. Remembered across launches.
    var showsOnionSkin: Bool = UserDefaults.standard.object(forKey: "showsOnionSkin") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsOnionSkin, forKey: "showsOnionSkin") }
    }

    /// Where objects were in the keyframe before the selected one, for those that have moved
    /// since. Nil when there's nothing to compare against.
    var onionSkinPoses: [ObjectID: Transform]? {
        guard showsOnionSkin, immersiveSpaceState == .open, !animator.isPlaying,
              let selected = animator.selectedKeyframe,
              let index = animator.timeline.index(of: selected.id), index > 0 else { return nil }
        let previous = animator.timeline.keyframes[index - 1]
        let moved = previous.poses.filter { id, pose in
            guard let now = selected.poses[id] else { return true }
            if let before = previous.characterPoses[id], let after = selected.characterPoses[id], !before.matches(after) {
                return true
            }
            return !KeyframeTimeline.posesMatch([id: pose], [id: now])
        }
        return moved.isEmpty ? nil : moved
    }

    /// The body poses for characters in the onion skin, from the previous keyframe.
    var onionSkinCharacterPoses: [ObjectID: CharacterPose] {
        guard let ghosts = onionSkinPoses, let selected = animator.selectedKeyframe,
              let index = animator.timeline.index(of: selected.id), index > 0 else { return [:] }
        return animator.timeline.keyframes[index - 1].characterPoses.filter { ghosts[$0.key] != nil }
    }

    /// Guides showing where each character looks, and the 180° line between two characters.
    /// Remembered across launches. They never appear in photos.
    var showsEyelines: Bool = UserDefaults.standard.bool(forKey: "showsEyelines") {
        didSet {
            UserDefaults.standard.set(showsEyelines, forKey: "showsEyelines")
            workspace.setEyelinesVisible(showsEyelines)
        }
    }

    /// Floating name tags above objects in the room. Remembered across launches.
    var showsObjectLabels: Bool = UserDefaults.standard.bool(forKey: "showsObjectLabels") {
        didSet { UserDefaults.standard.set(showsObjectLabels, forKey: "showsObjectLabels") }
    }

    /// The RealityKit entities for the staged composition.
    let workspace: WorkspaceScene
    let animator: KeyframeAnimator
    let generationService: any ModelGenerationService = ModelGenerationServiceProvider.makeService()

    /// True when prompts are matched to built-in objects instead of generated by Claude.
    var isSampleMode: Bool {
        _ = claudeKeyRevision
        return generationService.source == .sample
    }

    /// Changes when the Claude API key is saved or removed, so views re-read the key state.
    private var claudeKeyRevision = 0

    /// True when a Claude API key is saved on this device (not just set in the scheme).
    var hasSavedClaudeKey: Bool {
        _ = claudeKeyRevision
        return ClaudeAPIKey.saved != nil
    }

    /// Which Claude API key is in use, if any.
    enum ClaudeKeyStatus: Equatable {
        case none
        /// Saved in this device's Keychain. `hint` is its last four characters.
        case saved(hint: String)
        /// From the Xcode scheme's ANTHROPIC_API_KEY.
        case environment(hint: String)
    }

    var claudeKeyStatus: ClaudeKeyStatus {
        _ = claudeKeyRevision
        if let saved = ClaudeAPIKey.saved { return .saved(hint: ClaudeAPIKey.hint(for: saved)) }
        if let environment = ClaudeAPIKey.environment { return .environment(hint: ClaudeAPIKey.hint(for: environment)) }
        return .none
    }

    /// Saves the Claude API key to the Keychain. Returns false if it couldn't be saved.
    func saveClaudeKey(_ key: String) -> Bool {
        defer { claudeKeyRevision += 1 }
        return ClaudeAPIKey.save(key)
    }

    /// Checks a key with Claude, then saves it. Returns why it wasn't saved, or nil once it's
    /// connected. A key Claude rejects isn't saved; one that can't be checked (no internet)
    /// is saved anyway, with a note.
    func connectClaude(key: String) async -> (saved: Bool, message: String?) {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let problem = await ClaudeClient().verify(apiKey: key)
        let offline = problem?.hasPrefix("Couldn't reach") ?? false
        guard problem == nil || offline else { return (false, problem) }
        guard saveClaudeKey(key) else { return (false, "The key couldn't be saved to the Keychain.") }
        return (true, problem)
    }

    func removeClaudeKey() {
        ClaudeAPIKey.remove()
        claudeKeyRevision += 1
    }

    init() {
        let workspace = WorkspaceScene()
        self.workspace = workspace
        self.animator = KeyframeAnimator(scene: workspace)
        self.tableAnchoring = TableAnchoring(workspace: workspace)
        self.poseEditor = PoseEditor(workspace: workspace)
        self.capture = CaptureController(workspace: workspace)
        self.photoSync = PhotoSyncController(workspace: workspace, photos: photos)
        shotCamera = .standard(baseRadius: workspace.baseRadius)
        workspace.shotCameraRig.setPose(shotCamera)
        capture.shotCamera = { [unowned self] in self.workspace.captureCamera(for: self.shotCamera) }
        animator.onPlayheadApplied = { [weak self] shot in self?.timelineShotApplied(shot) }
        workspace.setEyelinesVisible(showsEyelines)
        // The room backdrop and its Always Show / Hide Between Photos preference are gone: the
        // backdrop is only ever in the shot camera's picture now.
        UserDefaults.standard.removeObject(forKey: "backdropVisibility")
        workspace.setBase(BaseTemplateBuilder.make(.grass), size: baseMeters)
        refreshProjects()
    }

    // MARK: Projects

    /// Every saved project, most recently edited first.
    private(set) var projects: [ProjectStore.Info] = []
    /// The project open in the workspace.
    private(set) var currentProject: ProjectStore.Info?
    /// What went wrong with the last project-list action (create, open, rename, and so on).
    private(set) var projectError: String?

    /// Something worth knowing about the open project, such as photos that couldn't be found.
    private(set) var projectNotice: String?

    func dismissProjectNotice() {
        projectNotice = nil
    }

    /// Photos the open project lists whose image files couldn't be read when it was opened.
    /// They aren't shown, but each save keeps them in the project file instead of erasing them.
    @ObservationIgnored private var missingPhotos: [ProjectState.Photo] = []

    var projectName: String { currentProject?.name ?? "Storyboard" }

    func refreshProjects() {
        do {
            try ProjectStore.migrateLegacyProjectIfNeeded()
        } catch {
            projectError = "Your earlier storyboard couldn't be moved into the project list. It's still stored and will be tried again next time."
        }
        projects = ProjectStore.list()
    }

    /// Creates and opens an empty project. Returns false, leaving the open project in place,
    /// if the open project's changes couldn't be saved first or the new one couldn't be made.
    @discardableResult
    func createProject() async -> Bool {
        projectError = nil
        guard saveNow() else { return false }
        let existing = Set(projects.map(\.name))
        var number = projects.count + 1
        while existing.contains("Storyboard \(number)") { number += 1 }
        do {
            let info = try ProjectStore.create(name: "Storyboard \(number)")
            return await load(info)
        } catch {
            projectError = "A new project couldn't be created."
            return false
        }
    }

    /// Starts a project from a ready-made set. Animated starters come with keyframes; the
    /// prepared demo also comes with its characters posed shot by shot and its props locked.
    /// The set-up isn't undoable: undo starts from the finished starter.
    /// Returns false if the project couldn't be created.
    @discardableResult
    func createProject(from starter: StarterScene) async -> Bool {
        guard await createProject() else { return false }
        guard starter != .blank else { return true }

        applyBaseTemplate(starter.template)
        var placed: [(StarterScene.Placement, Entity)] = []
        var props: [ObjectID] = []
        for placement in starter.placements {
            placeCatalogObject(placement.kind, color: placement.color, name: placement.name)
            guard let id = selectedObjectID, let object = workspace.object(withID: id) else { continue }
            object.position = [placement.x, 0, placement.z]
            object.orientation = simd_quatf(angle: placement.yawDegrees * .pi / 180, axis: [0, 1, 0])
            ObjectGravitySystem.keepAboveSurface(object)
            placed.append((placement, object))
            props.append(id)
        }

        // The cast, posed for the first shot.
        var cast: [(StarterScene.CastMember, ObjectID, Entity)] = []
        for member in starter.cast {
            placeCharacter(member.kind)
            guard let id = selectedObjectID, let object = workspace.object(withID: id) else { continue }
            if let color = member.color { recolorSelectedObject(color) }
            renameObject(id, to: member.name)
            cast.append((member, id, object))
        }
        func pose(forShot shot: Int) {
            for (member, _, object) in cast where member.beats.indices.contains(shot) {
                let beat = member.beats[shot]
                object.position = [beat.x, 0, beat.z]
                object.orientation = simd_quatf(angle: beat.yawDegrees * .pi / 180, axis: [0, 1, 0])
                _ = poseEditor.setPose(beat.pose.pose, on: object)
                ObjectGravitySystem.keepAboveSurface(object)
            }
        }
        for (member, id, object) in cast {
            if let name = member.looksAt, let target = cast.first(where: { $0.0.name == name }) {
                lookTargets[id] = target.1
                applyLookTarget(to: object, id: id)
            }
            if member.walks { animator.walkers.insert(id) }
        }
        selectObject(nil)
        objectNote = nil

        if !starter.shots.isEmpty {
            for (index, shot) in starter.shots.enumerated() {
                pose(forShot: index)
                LookTracking.aimAll(in: workspace.objectsContainer)
                let keyframe = animator.addKeyframe()
                animator.setShotType(shot.shotType, for: keyframe.id)
                animator.setNote(shot.note, for: keyframe.id)
                animator.setDialogue(shot.dialogue, for: keyframe.id)
                animator.setAction(shot.action, for: keyframe.id)
                if shot.time > keyframe.time { _ = animator.retimeKeyframe(keyframe.id, to: shot.time) }
            }
            // Each shot's camera: the starter's ready-made angle, else the standard view.
            let angles = starter.photoAngles
            for (index, keyframe) in animator.timeline.keyframes.enumerated() {
                let shot = angles[index].map { ShotCamera.looking(from: $0.eye, at: $0.target, lens: $0.lens, format: captureLook.format) }
                    ?? .standard(baseRadius: workspace.baseRadius, lens: captureLens, format: captureLook.format)
                animator.setShot(shot, for: keyframe.id)
            }
            if let first = animator.timeline.keyframes.first {
                if let title = starter.sceneTitle { animator.setSceneTitle(title, forSceneContaining: first.id) }
                animator.select(first)
            }
        } else if starter.isAnimated {
            // A moving prop (the street corner's car): one shot before it moves, one after,
            // with the storyboard's boxes filled in from `scripts` when the starter has them.
            let scripts = starter.motionShots
            func label(_ index: Int, default shotType: ShotType) {
                guard let id = animator.selectedKeyframeID else { return }
                let script = scripts.indices.contains(index) ? scripts[index] : nil
                animator.setShotType(script?.shotType ?? shotType, for: id)
                animator.setDialogue(script?.dialogue ?? "", for: id)
                animator.setAction(script?.action ?? "", for: id)
                animator.setNote(script?.note ?? "", for: id)
            }
            animator.addKeyframe()
            label(0, default: .establishing)
            for (placement, object) in placed {
                guard let target = placement.movesTo else { continue }
                object.position = [target.x, object.position.y, target.y]
            }
            animator.addKeyframe()
            label(1, default: .wide)
            animator.fillMissingShots { _ in .standard(baseRadius: self.workspace.baseRadius, lens: self.captureLens,
                                                       format: self.captureLook.format) }
        }
        if starter.locksProps {
            lockedObjectIDs = Set(props)
            applyLocks()
        }
        autoSaveTask?.cancel()
        autoSaveTask = nil
        undoStack.removeAll()
        redoStack.removeAll()
        isCustomizing = false
        if starter.isPrepared, let id = currentProject?.id {
            renameProject(id, to: starter.name)
        }
        documentChanged()
        saveNow()
        refreshProjects()
        return true
    }

    /// The prepared demo project, if one has been made on this device.
    var demoProject: ProjectStore.Info? {
        guard let id = UserDefaults.standard.string(forKey: Self.demoProjectKey).flatMap(UUID.init(uuidString:)) else { return nil }
        return projects.first { $0.id == id }
    }

    /// Where the demo's project ID is kept. A separate key while projects are stored elsewhere
    /// (the Debug presentation capture), so that copy never replaces the real demo.
    static var demoProjectKey: String {
        ProjectStore.storageOverride == nil ? "demoProjectID" : "demoProjectID-override"
    }

    /// Opens the prepared demo, making it first if it doesn't exist yet (or `fresh` is set,
    /// which replaces the old one with a new copy). Returns false if it couldn't be opened.
    @discardableResult
    func openDemo(fresh: Bool = false) async -> Bool {
        if let existing = demoProject {
            if !fresh {
                guard await openProject(existing) else { return false }
                await prepareDemoOnOpen()
                return true
            }
            if currentProject?.id == existing.id {
                guard saveNow() else { return false }
            }
            UserDefaults.standard.removeObject(forKey: Self.demoStageKey(existing.id))
            UserDefaults.standard.removeObject(forKey: Self.demoShotsKey(existing.id))
            deleteProject(existing.id)
        }
        guard await createProject(from: .walkHome), let id = currentProject?.id else { return false }
        UserDefaults.standard.set(id.uuidString, forKey: Self.demoProjectKey)
        UserDefaults.standard.set(animator.timeline.keyframes.map(\.id.uuidString), forKey: Self.demoShotsKey(id))
        refreshDemoStage()
        await prepareDemoOnOpen()
        return true
    }

    /// Opens a saved project. Returns false if it couldn't be opened, either because the
    /// open project's changes couldn't be saved first or because its file can't be read.
    @discardableResult
    func openProject(_ info: ProjectStore.Info) async -> Bool {
        guard currentProject?.id != info.id else { return true }
        projectError = nil
        guard saveNow() else { return false }
        return await load(info)
    }

    func renameProject(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        projectError = nil
        do {
            try ProjectStore.rename(id, to: name)
            if currentProject?.id == id { currentProject?.name = name }
        } catch {
            projectError = "That project couldn't be renamed."
        }
        refreshProjects()
    }

    /// Copies a project so a variation can be tried without changing the original.
    func duplicateProject(_ id: UUID) {
        projectError = nil
        if currentProject?.id == id { saveNow() }
        guard let original = projects.first(where: { $0.id == id }) else { return }
        let existing = Set(projects.map(\.name))
        var name = "\(original.name) Copy"
        var number = 2
        while existing.contains(name) {
            name = "\(original.name) Copy \(number)"
            number += 1
        }
        do {
            _ = try ProjectStore.duplicate(id, name: name)
        } catch {
            projectError = "That project couldn't be duplicated."
        }
        refreshProjects()
    }

    func deleteProject(_ id: UUID) {
        projectError = nil
        do {
            try ProjectStore.delete(id)
        } catch {
            projectError = "That project couldn't be deleted."
            refreshProjects()
            return
        }
        if currentProject?.id == id {
            currentProject = nil
            resetToEmptyProject()
            ImportedModels.keepOnly([])
            // Its unsaved changes went with it.
            hasUnsavedChanges = false
            saveError = nil
        }
        refreshProjects()
    }

    /// Clears everything, then loads a project's saved content (if it has any).
    ///
    /// If the saved file exists but can't be read, nothing is opened: opening it empty
    /// would let the next auto-save overwrite the project with a blank one.
    private func load(_ info: ProjectStore.Info) async -> Bool {
        let loaded: ProjectStore.LoadedProject?
        do {
            loaded = try ProjectStore.load(info.id)
        } catch {
            projectError = "“\(info.name)” couldn't be opened because its file can't be read."
            return false
        }

        let usedModels = Set(loaded?.saved.state.objects.compactMap(\.recipe.importedFileID) ?? [])
        let missingModels = await loadImportedModels(usedModels, in: info.id)
        // The open project stayed editable while the models loaded; keep anything changed meanwhile.
        guard saveNow() else { return false }

        resetToEmptyProject()
        currentProject = info
        isCustomizing = false
        isComposingShot = false
        refreshShotCameraPresentation()
        saveError = nil

        if let loaded {
            missingPhotos = loaded.missingPhotos
            var notices: [String] = []
            if !missingPhotos.isEmpty {
                let count = missingPhotos.count
                notices.append(count == 1
                    ? "1 photo in this project couldn't be found, so it isn't shown."
                    : "\(count) photos in this project couldn't be found, so they aren't shown.")
            }
            if missingModels > 0 {
                notices.append(missingModels == 1
                    ? "1 imported model couldn't be read, so a gray box stands in for it."
                    : "\(missingModels) imported models couldn't be read, so gray boxes stand in for them.")
            }
            projectNotice = notices.isEmpty ? nil : notices.joined(separator: " ")
            isRestoring = true
            restoreBackdrops(loaded)
            photos.load(loaded.photos, primaries: loaded.saved.state.primaryPhotoIDs)
            captureLens = loaded.saved.captureLens
            captureLighting = loaded.saved.captureLighting ?? .studio
            captureLook = loaded.saved.captureLook ?? .standard
            isRestoring = false
            restore(loaded.saved.state)
        }
        // The previous project's models are no longer needed. They're kept until its objects
        // are cleared, in case anything rebuilt them while this project's models loaded.
        ImportedModels.keepOnly(usedModels)

        await prepareBuiltInSky()
        hasUnsavedChanges = false
        refreshProjects()
        // An empty set has nothing to explore yet, so it opens ready to build.
        if objects.isEmpty {
            isCustomizing = true
            customizeSection = .objects
        }
        refreshDemoStage()
        return true
    }

    /// Loads the imported model files a project uses, so its objects can be built, after
    /// deleting stored files it no longer uses. Returns how many couldn't be read.
    private func loadImportedModels(_ used: Set<UUID>, in project: UUID) async -> Int {
        ProjectStore.removeUnusedModels(in: project, keeping: used)
        var unreadable = 0
        for fileID in used where !ImportedModels.isLoaded(fileID) {
            do {
                try await ImportedModels.load(fileID, from: ProjectStore.modelFile(project, fileID))
            } catch {
                unreadable += 1
            }
        }
        return unreadable
    }

    private func resetToEmptyProject() {
        isBaseConfirmed = false
        restore(.empty)
        photos.reset()
        undoStack.removeAll()
        redoStack.removeAll()
        selectedLibraryPhotoID = nil
        objectNote = nil
        baseNote = nil
        baseError = nil
        backdrops.reset()
        missingPhotos = []
        projectNotice = nil
        isRestoring = true
        captureLens = .standard
        captureLighting = .studio
        captureLook = .standard
        isRestoring = false
    }

    // MARK: Table placement

    typealias TablePlacement = TableAnchoring.Placement

    /// Set when the person says the base is where they want it (from the guide, or by
    /// choosing a surface), so the guide moves on even when no table can be found.
    var isBaseConfirmed = false

    /// The base is ready to build on: it's on a table, or the person has accepted where it is.
    var isBaseReady: Bool { tablePlacement == .onTable || isBaseConfirmed }

    func confirmBase() {
        isBaseConfirmed = true
    }

    /// Keeps the base on a real table in the room.
    let tableAnchoring: TableAnchoring

    var tablePlacement: TablePlacement { tableAnchoring.placement }

    func workspaceDidOpen() async {
        SceneFeedback.isEnabled = true
        SoundEffects.preload()
        updateLightingPreview()
        await tableAnchoring.start()
    }

    func workspaceDidClose() {
        SceneFeedback.isEnabled = false
        isComposingShot = false
        refreshShotCameraPresentation()
        Task { await workspace.setLightingPreview(nil, camera: viewerCamera()) }
        cancelCapture()
        saveNow()
        refreshProjects()
        animator.pause()
        tableAnchoring.stop()
    }

    // MARK: Base

    enum BaseOrigin: Equatable {
        case template(BaseTemplate)
        case generated(ModelSource)
    }

    struct BaseSummary {
        let name: String
        let origin: BaseOrigin
    }

    private(set) var base = BaseSummary(name: BaseTemplate.grass.name, origin: .template(.grass))
    /// How to rebuild the current base (undo, reopening the app).
    @ObservationIgnored private var baseRecipe: ModelRecipe = .baseTemplate(BaseTemplate.grass.rawValue)
    /// Diameter of the round base, in centimeters.
    var baseWidth: Double = BaseSizeLimits.defaultWidth {
        didSet {
            // Undo and redo set the width back even when it didn't change; re-placing the
            // base then would throw away wherever the user moved it.
            guard baseWidth != oldValue else { return }
            workspace.setBaseSize(baseMeters)
            // A floating base moves out so a bigger one still clears the panel.
            if tablePlacement != .onTable { workspace.placeBaseFloating() }
            documentChanged()
        }
    }

    /// Call when the size slider is first touched, so one drag is one undo step.
    func beginBaseResize() {
        checkpoint()
    }
    private var baseMeters: Float { Float(baseWidth) / 100 }

    /// Sizes the base to fit within the table's shorter side, leaving a margin at the edges.
    func fitBaseToTable() {
        guard !isSceneLocked, let table = tableAnchoring.anchoredTableSize else { return }
        checkpoint()
        let fitted = Double(min(table.width, table.depth)) * 100 * 0.9
        let stepped = (fitted / BaseSizeLimits.step).rounded(.down) * BaseSizeLimits.step
        baseWidth = min(max(stepped, BaseSizeLimits.range.lowerBound), BaseSizeLimits.range.upperBound)
        // The base may have been pushed toward the table's far side; re-place it so the
        // bigger base still fits on the table.
        tableAnchoring.reseat()
    }
    func applyBaseTemplate(_ template: BaseTemplate) {
        guard !isSceneLocked else { return }
        checkpoint()
        workspace.setBase(BaseTemplateBuilder.make(template), size: baseMeters)
        base = BaseSummary(name: template.name, origin: .template(template))
        baseRecipe = .baseTemplate(template.rawValue)
        baseNote = nil
        baseError = nil
        documentChanged()
    }

    // MARK: Generating a base

    var basePrompt = ""
    private(set) var isGeneratingBase = false
    private(set) var baseNote: String?
    private(set) var baseError: String?

    var canGenerateBase: Bool {
        !isSceneLocked && !isGeneratingBase && !basePrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Designs a base from the prompt (with Claude when a key is set up; otherwise the prompt
    /// is matched to a built-in surface) and puts it under the set. One undo step.
    func generateBase() async {
        guard canGenerateBase else { return }
        let prompt = basePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        isGeneratingBase = true
        baseError = nil
        defer { isGeneratingBase = false }

        do {
            let model = try await generationService.generateBase(prompt: prompt)
            // The scene may have been locked while Claude was working.
            guard !isSceneLocked else { return }
            checkpoint()
            workspace.setBase(model.entity, size: baseMeters)
            if case .baseTemplate(let name) = model.recipe, let template = BaseTemplate(rawValue: name) {
                base = BaseSummary(name: model.displayName, origin: .template(template))
            } else {
                base = BaseSummary(name: model.displayName, origin: .generated(model.source))
            }
            baseRecipe = model.recipe
            baseNote = model.note
            documentChanged()
        } catch {
            baseError = error.localizedDescription
        }
    }

    // MARK: Objects

    struct ObjectSummary: Identifiable {
        let id: ObjectID
        let name: String
        let source: ModelSource
        let recipe: ModelRecipe
    }

    private(set) var objects: [ObjectSummary] = []
    private(set) var selectedObjectID: ObjectID?
    /// Set when the scene asks the Objects tab to bring an object's row into view; the
    /// panel scrolls to it and clears this.
    var objectToReveal: ObjectID?

    /// From the toolbar over an object in the scene: open Customize at the object's row.
    func showSelectedObjectInPanel() {
        guard let id = selectedObjectID else { return }
        isCustomizing = true
        customizeSection = .objects
        objectToReveal = id
    }
    var objectPrompt = ""
    private(set) var isGeneratingObject = false
    private(set) var objectNote: String?
    private(set) var objectError: String?

    var hasObjects: Bool { !objects.isEmpty }

    /// Where an object appears in the animation, for the Objects list.
    func keyframeMembership(of id: ObjectID) -> String {
        let keyframes = animator.timeline.keyframes
        guard !keyframes.isEmpty else { return "" }
        let numbers = keyframes.enumerated().compactMap { index, keyframe in
            keyframe.poses[id] != nil ? index + 1 : nil
        }
        if numbers.isEmpty { return "No keyframes" }
        if numbers.count == keyframes.count && keyframes.count > 1 { return "All keyframes" }
        if numbers.count == 1 { return "Keyframe \(numbers[0])" }
        return "Keyframes " + numbers.map(String.init).joined(separator: ", ")
    }
    var selectedObject: ObjectSummary? { objects.first { $0.id == selectedObjectID } }

    var canGenerateObject: Bool {
        canAddObjects && !isGeneratingObject && !objectPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func generateObject() async {
        guard canGenerateObject else { return }
        let prompt = objectPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        animator.pause()
        isGeneratingObject = true
        objectError = nil
        defer { isGeneratingObject = false }

        do {
            let model = try await generationService.generateObject(prompt: prompt)
            place(model)
            objectPrompt = ""
        } catch {
            objectError = error.localizedDescription
        }
    }

    /// Renders of each built-in object for the library tray.
    let catalogThumbnails = CatalogThumbnails()

    /// Places a built-in object straight from the library tray.
    func placeCatalogObject(_ kind: SampleObjectCatalog.Kind, color: String? = nil, name: String? = nil) {
        guard canAddObjects else { return }
        animator.pause()
        objectError = nil
        let recipe = ModelRecipe.sampleObject(kind: kind.rawValue, color: color)
        place(GeneratedModel(displayName: name ?? recipe.defaultName ?? kind.name, source: .sample,
                             recipe: recipe,
                             entity: SampleObjectCatalog.make(kind, tint: SampleObjectCatalog.color(named: color)),
                             note: nil))
    }

    // Imported models

    private(set) var isImportingModel = false
    var canImportModel: Bool { canAddObjects && currentProject != nil && !isImportingModel }

    /// Copies a USDZ file into the project and places it, fitted to the size of the built-in
    /// objects. It moves and resizes as a whole; only built-in characters can be posed.
    func importModel(from url: URL) async {
        guard canAddObjects, let project = currentProject, !isImportingModel else { return }
        animator.pause()
        objectError = nil
        objectNote = nil
        isImportingModel = true
        defer { isImportingModel = false }

        let name = Self.modelName(for: url)
        let fileID: UUID
        do {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            fileID = try ProjectStore.importModel(from: url, into: project.id)
        } catch {
            objectError = "“\(url.lastPathComponent)” couldn't be copied into the project. \(error.localizedDescription)"
            return
        }
        do {
            try await ImportedModels.load(fileID, from: ProjectStore.modelFile(project.id, fileID))
        } catch {
            ProjectStore.removeModel(fileID, from: project.id)
            let reason = (error as? ImportedModels.ImportError)?.localizedDescription
                ?? "It may be damaged, or not a USDZ file."
            objectError = "“\(url.lastPathComponent)” couldn't be opened as a 3D model. \(reason)"
            return
        }
        // Another project may have been opened while the file loaded.
        guard currentProject?.id == project.id, let entity = ImportedModels.instance(of: fileID) else { return }
        place(GeneratedModel(displayName: name, source: .imported,
                             recipe: .importedModel(fileID: fileID, name: name), entity: entity, note: nil))
    }

    /// A readable object name from a file name: "old_red-barn.usdz" → "old red barn".
    static func modelName(for url: URL) -> String {
        let words = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .joined(separator: " ")
        return words.isEmpty ? "Model" : words
    }

    // MARK: Characters

    /// Places a built-in poseable character.
    func placeCharacter(_ kind: CharacterKind) {
        guard canAddObjects else { return }
        animator.pause()
        objectError = nil
        let recipe = ModelRecipe.character(kind: kind.rawValue, color: nil, proportions: kind.proportions)
        place(GeneratedModel(displayName: kind.name, source: .sample, recipe: recipe,
                             entity: CharacterBuilder.make(kind, proportions: kind.proportions, tint: nil), note: nil))
    }

    /// Every character in the scene, for choosing one in the Pose Studio.
    var characters: [ObjectSummary] { objects.filter { $0.recipe.characterKind != nil } }

    /// Poses the selected character. Views go through the methods below, which add undo and saving.
    let poseEditor: PoseEditor

    /// The body part selected in the Pose Studio.
    var selectedJoint: Joint? { poseEditor.selectedJoint }
    /// Poses saved for reuse, shared by every project.
    var savedPoses: [SavedPose] { poseEditor.savedPoses }
    var poseLibraryError: String? { poseEditor.libraryError }
    /// True while a body part is being dragged in the Pose Studio.
    var isPoseDragging: Bool { poseEditor.isDragging }

    var isSelectedObjectCharacter: Bool { selectedObject?.recipe.characterKind != nil }

    private var selectedCharacterEntity: Entity? {
        guard isSelectedObjectCharacter, let id = selectedObjectID else { return nil }
        return workspace.object(withID: id)
    }

    /// Reading this makes a view refresh whenever a pose may have changed: an edit, undo or
    /// redo, scrubbing, or playback.
    private func observePoseChanges() {
        _ = poseEditor.revision
        _ = animator.playhead
        _ = undoStack.count
        _ = redoStack.count
    }

    /// The selected character's current pose.
    var selectedCharacterPose: CharacterPose? {
        observePoseChanges()
        return selectedCharacterEntity.flatMap { poseEditor.pose(of: $0) }
    }

    func selectJoint(_ joint: Joint?) {
        poseEditor.selectJoint(joint)
    }

    /// Call when a joint slider is first touched, so one drag is one undo step.
    func beginPoseChange() {
        animator.pause()
        checkpoint()
    }

    /// Call when a joint slider is let go: the pose is saved into the selected keyframe.
    func endPoseChange() {
        sceneEdited()
    }

    /// Runs a pose edit on the selected character; if it changed the pose, the latest export
    /// is out of date.
    private func editSelectedPose(_ edit: (Entity) -> Bool) {
        guard !isSelectedObjectProtected, let object = selectedCharacterEntity, edit(object) else { return }
        exports.invalidate()
    }

    /// Sets one joint angle on the selected character, live (wrap in begin/endPoseChange).
    /// The part stops where it would sink into the body.
    func setJointAngle(_ value: Float, axis: JointAxis, of joint: Joint) {
        guard !isSelectedObjectProtected else { return }
        stopLookingIfPosing(joint)
        editSelectedPose { poseEditor.setJointAngle(value, axis: axis, of: joint, on: $0) }
    }

    /// Steps one joint angle by a fixed amount, as its own undo step.
    func nudgeJoint(_ joint: Joint, axis: JointAxis, by delta: Float) {
        guard allowsEditing(selectedObjectID), let pose = selectedCharacterPose else { return }
        beginPoseChange()
        setJointAngle(pose[joint][axis] + delta, axis: axis, of: joint)
        endPoseChange()
    }

    func resetJoint(_ joint: Joint) {
        guard allowsEditing(selectedObjectID), var pose = selectedCharacterPose, !pose[joint].isZero else { return }
        pose[joint] = .zero
        beginPoseChange()
        stopLookingIfPosing(joint)
        editSelectedPose { poseEditor.setPose(pose, on: $0) }
        endPoseChange()
    }

    /// Back to standing straight. Where the character stands and its size don't change.
    func resetPose() {
        applyPose(.neutral)
    }

    /// Swaps left and right, as if seen in a mirror.
    func mirrorPose() {
        guard let pose = selectedCharacterPose else { return }
        applyPose(pose.mirrored)
    }

    /// Replaces the selected character's pose, keeping its place in the scene and size.
    func applyPose(_ pose: CharacterPose) {
        guard allowsEditing(selectedObjectID), let current = selectedCharacterPose, !current.matches(pose, tolerance: 0.01) else { return }
        beginPoseChange()
        editSelectedPose { poseEditor.setPose(pose, on: $0) }
        endPoseChange()
    }

    /// Changes one of the selected character's hands: open, fist, pointing, and so on.
    func setHandShape(_ shape: HandShape, for hand: Hand) {
        guard allowsEditing(selectedObjectID), var pose = selectedCharacterPose, pose[hand] != shape else { return }
        pose[hand] = shape
        beginPoseChange()
        editSelectedPose { poseEditor.setPose(pose, on: $0) }
        endPoseChange()
    }

    /// Curls a character's hand round what it's holding, or relaxes it after letting go.
    private func setHandShape(_ shape: HandShape, for hand: Hand, ofCharacter id: ObjectID, onlyIf current: HandShape? = nil) {
        guard let character = workspace.object(withID: id), var pose = poseEditor.pose(of: character),
              current.map({ pose[hand] == $0 }) ?? true else { return }
        pose[hand] = shape
        poseEditor.setPose(pose, on: character)
    }

    func applyPreset(_ preset: PosePreset) {
        applyPose(preset.pose)
        objectNote = preset.requirement
    }

    /// A note about the last look or sit, such as a target the head couldn't turn far enough
    /// to face. Cleared by the next one, or by choosing another object.
    private(set) var poseNote: String?

    // Looking at things

    /// What each character keeps looking at, by character. Saved with the project.
    private(set) var lookTargets: [ObjectID: ObjectID] = [:]

    /// What the selected character is looking at, if anything.
    var selectedLookTarget: ObjectSummary? {
        guard let id = selectedObjectID, let target = lookTargets[id] else { return nil }
        return objects.first { $0.id == target }
    }

    /// The selected character looks at another object or character (at its eyes) and keeps
    /// looking: its head, neck, and chest follow the target whenever either moves, through
    /// editing, playback, and renders, until `stopLookingSelectedCharacter()` or the head is
    /// posed by hand. One undo step.
    func lookSelectedCharacter(at targetID: ObjectID) {
        guard let id = selectedObjectID, targetID != id, allowsEditing(id), let object = selectedCharacterEntity,
              let target = workspace.object(withID: targetID), let point = LookTracking.point(of: target) else { return }
        poseNote = nil
        beginPoseChange()
        lookTargets[id] = targetID
        applyLookTarget(to: object, id: id)
        if LookTracking.aim(object) {
            poseEditor.poseChanged()
            exports.invalidate()
        }
        endPoseChange()
        if let off = poseEditor.lookError(at: point, on: object), off > 8 {
            poseNote = "That's as far as the head can turn. Turn the whole character toward it to look straight at it."
        }
    }

    /// Whether the selected character walks when it moves between keyframes.
    var selectedCharacterWalks: Bool {
        get { selectedObjectID.map { animator.walkers.contains($0) } ?? false }
        set {
            guard let id = selectedObjectID, isSelectedObjectCharacter, newValue != selectedCharacterWalks,
                  allowsEditing(id) else { return }
            checkpoint()
            if newValue { animator.walkers.insert(id) } else { animator.walkers.remove(id) }
            exports.invalidate()
            documentChanged()
        }
    }

    /// The selected character stops following its target; its head stays where it is.
    func stopLookingSelectedCharacter() {
        guard let id = selectedObjectID, lookTargets[id] != nil, allowsEditing(id),
              let object = selectedCharacterEntity else { return }
        checkpoint()
        lookTargets[id] = nil
        applyLookTarget(to: object, id: id)
        documentChanged()
    }

    /// Posing the head, neck, or chest by hand ends looking at something, which would
    /// otherwise turn them straight back.
    private func stopLookingIfPosing(_ joint: Joint) {
        guard [.chest, .neck, .head].contains(joint), let id = selectedObjectID, lookTargets[id] != nil,
              let object = selectedCharacterEntity else { return }
        lookTargets[id] = nil
        applyLookTarget(to: object, id: id)
    }

    /// Makes the entity match `lookTargets`.
    private func applyLookTarget(to entity: Entity, id: ObjectID) {
        if let target = lookTargets[id] {
            entity.components.set(LookTargetComponent(target: target))
        } else {
            entity.components.remove(LookTargetComponent.self)
        }
    }

    // Leaning

    /// Leans the selected character on an object with its back, a shoulder, or a hand.
    /// One undo step. If the object can't be leaned on that way, nothing changes and
    /// `poseNote` says why.
    func leanSelectedCharacter(on supportID: ObjectID, with part: LeanPart) {
        guard allowsEditing(selectedObjectID), let object = selectedCharacterEntity, let support = workspace.object(withID: supportID),
              let supportName = objects.first(where: { $0.id == supportID })?.name else { return }
        poseNote = nil
        beginPoseChange()
        let result = poseEditor.lean(object, on: support, with: part)
        if result == .leaning || result == .steppedCloser {
            exports.invalidate()
            workspace.showSelection(on: object)
        }
        endPoseChange()
        objectNote = nil
        switch result {
        case .surfaceTooLow where part == .hip:
            poseNote = "\(supportName)'s top isn't at hip height (about a table or car hood). Try Sit On for something lower."
        case .surfaceTooLow where part == .elbows:
            poseNote = "\(supportName)'s top isn't at table height for leaning on the elbows."
        case .surfaceTooLow:
            poseNote = "\(supportName) is too low to lean a back or shoulder on. Try a hand, or Sit On."
        case .noSide:
            poseNote = "The character is standing over \(supportName). Move it beside it first."
        case .steppedCloser:
            poseNote = "Stepped closer so the hand could reach."
        default:
            break
        }
    }

    // Holding hands

    /// Other characters the selected one can hold hands with.
    var handHoldPartners: [ObjectSummary] { characters.filter { $0.id != selectedObjectID } }

    /// The selected character and another hold hands: the hands nearest each other meet
    /// between them, and the other steps closer if needed. One undo step.
    func holdHands(with otherID: ObjectID) {
        guard allowsEditing(selectedObjectID), allowsEditing(otherID), let object = selectedCharacterEntity,
              let other = workspace.object(withID: otherID),
              other.components.has(CharacterPoseComponent.self) else { return }
        poseNote = nil
        beginPoseChange()
        if poseEditor.holdHands(object, with: other) { exports.invalidate() }
        endPoseChange()
    }

    // Sitting

    /// What the selected character can sit on: any object that isn't a character or held.
    var seats: [ObjectSummary] {
        objects.filter { $0.recipe.characterKind == nil && holds[$0.id] == nil && $0.id != selectedObjectID }
    }

    /// Sits the selected character on an object: sitting pose, legs bent to the seat's
    /// height, moved so its hips are on top. One undo step.
    func sitSelectedCharacter(on seatID: ObjectID) {
        guard allowsEditing(selectedObjectID), let object = selectedCharacterEntity,
              let seat = workspace.object(withID: seatID) else { return }
        poseNote = nil
        beginPoseChange()
        let result = poseEditor.sit(object, on: seat, sittingPose: PosePreset.sitting.pose)
        if result != nil { exports.invalidate() }
        endPoseChange()
        objectNote = nil
        if result == .seatTooHigh {
            poseNote = "That seat is higher than this character's legs reach, so it sits lower with its feet on the ground. Make the seat smaller or the character taller."
        }
    }

    /// Saves the selected character's pose for reuse in any project. A pose with the same
    /// name is replaced.
    func saveCurrentPose(named name: String) {
        guard let pose = selectedCharacterPose else { return }
        poseEditor.savePose(pose, named: name)
    }

    func deleteSavedPose(_ saved: SavedPose) {
        poseEditor.deleteSavedPose(saved)
    }

    // Body shape

    var selectedCharacterProportions: CharacterProportions? { selectedObject?.recipe.characterProportions }

    /// Call when a proportion slider is first touched, so one drag is one undo step.
    func beginProportionsChange() {
        guard !isSelectedObjectProtected else { return }
        animator.pause()
        checkpoint()
    }

    /// Reshapes the selected character, live. Its pose, place, and keyframes are kept.
    func setSelectedCharacterProportions(_ proportions: CharacterProportions) {
        guard let summary = selectedObject, !isProtected(summary.id),
              case .character(let kind, let color, let current) = summary.recipe,
              let object = workspace.object(withID: summary.id) else { return }
        let proportions = proportions.clamped
        guard proportions != current else { return }
        let recipe = ModelRecipe.character(kind: kind, color: color, proportions: proportions)
        guard let content = recipe.makeEntity() else { return }
        rebuildContent(of: object, with: content, recipe: recipe)
        updateSummary(summary.id) { ObjectSummary(id: $0.id, name: $0.name, source: $0.source, recipe: recipe) }
        workspace.showSelection(on: object)
        documentChanged()
    }

    func endProportionsChange() {
        sceneEdited()
    }

    // Hands and feet

    /// The selected limb's hand or foot position relative to its shoulder or hip, at human
    /// scale in meters: x outward from the body, y up, z forward.
    func reach(of limb: Limb) -> SIMD3<Float>? {
        observePoseChanges()
        return selectedCharacterEntity.flatMap { poseEditor.reach(of: limb, on: $0) }
    }

    func bendDirection(of limb: Limb) -> Float? {
        observePoseChanges()
        return selectedCharacterEntity.flatMap { poseEditor.bendDirection(of: limb, on: $0) }
    }

    /// Moves the hand or foot to `reach` (as from `reach(of:)`), live; wrap in begin/endPoseChange.
    func setReach(_ reach: SIMD3<Float>, of limb: Limb) {
        editSelectedPose { poseEditor.setReach(reach, of: limb, on: $0) }
    }

    /// Turns the elbow or knee around the line to the hand or foot, live.
    func setBendDirection(_ degrees: Float, of limb: Limb) {
        editSelectedPose { poseEditor.setBendDirection(degrees, of: limb, on: $0) }
    }

    // Dragging body parts (Pose Studio)

    /// Swings a joint to follow a drag: `from` and `to` are the drag's start and current
    /// directions from the joint, in its parent's space. End with `endPoseDrag()`.
    func swingJoint(_ joint: Joint, from: SIMD3<Float>, to: SIMD3<Float>) {
        guard !isSelectedObjectProtected else { return }
        stopLookingIfPosing(joint)
        editSelectedPose { poseEditor.swingJoint(joint, from: from, to: to, on: $0, beginning: beginPoseChange) }
    }

    /// Moves a hand or foot with a drag, bending the arm or leg to follow: `from` and `to`
    /// are the drag's start and current points relative to the shoulder or hip, in the
    /// solver's space. End with `endPoseDrag()`.
    func dragHand(_ limb: Limb, from: SIMD3<Float>, to: SIMD3<Float>) {
        editSelectedPose { poseEditor.dragHand(limb, from: from, to: to, on: $0, beginning: beginPoseChange) }
    }

    /// Finishes a drag: the body settles back onto its feet and the edit is saved.
    func endPoseDrag() {
        let object = selectedCharacterEntity
        guard poseEditor.endDrag(on: object) else { return }
        if object != nil { exports.invalidate() }
        endPoseChange()
    }

    /// Swaps an object's geometry, keeping a character's pose (or giving a new character one).
    private func rebuildContent(of object: Entity, with content: Entity, recipe: ModelRecipe, pose: CharacterPose? = nil) {
        let previousPose = workspace.characterPose(of: object)
        workspace.replaceContent(of: object, with: content)
        if recipe.characterKind != nil {
            workspace.setCharacterPose(pose ?? previousPose ?? .neutral, on: object)
        } else {
            object.components.remove(CharacterPoseComponent.self)
        }
        poseEditor.poseChanged()
    }

    // Pose Studio

    /// The large copy of the selected character shown in the Pose Studio window.
    var poseStudio: PoseStudioScene { poseEditor.studio }
    var isPoseStudioOpen: Bool {
        get { poseEditor.isStudioOpen }
        set { poseEditor.isStudioOpen = newValue }
    }

    /// Keeps the studio's figure matching the selected character.
    func updatePoseStudio() {
        poseEditor.updateStudio(recipe: isSelectedObjectCharacter ? selectedObject?.recipe : nil,
                                pose: selectedCharacterPose)
    }

    // MARK: Naming

    /// A name no other object has: "Tree", then "Tree 2", "Tree 3", so every object can be
    /// told apart in lists, labels, and keyframes.
    func uniqueObjectName(_ name: String, excluding id: ObjectID? = nil) -> String {
        let taken = Set(objects.filter { $0.id != id }.map(\.name))
        guard taken.contains(name) else { return name }
        let stem = Self.nameStem(name)
        var number = 2
        while taken.contains("\(stem) \(number)") { number += 1 }
        return "\(stem) \(number)"
    }

    /// "Tree 3" → "Tree". Names without a trailing number are returned unchanged.
    static func nameStem(_ name: String) -> String {
        guard let space = name.lastIndex(of: " "), Int(name[name.index(after: space)...]) != nil else { return name }
        return String(name[..<space])
    }

    /// True for names the app gave on its own, such as "Red House" or "Red House 2", which
    /// can follow the object when it's recolored. Custom names are kept.
    static func isAutomaticName(_ name: String, for defaultName: String?) -> Bool {
        guard let defaultName else { return false }
        return nameStem(name) == defaultName || name == defaultName
    }

    private func place(_ model: GeneratedModel) {
        checkpoint()
        let id = ObjectID()
        let name = uniqueObjectName(model.displayName)
        let object = workspace.addObject(model.entity, name: name, id: id)
        if model.recipe.characterKind != nil { workspace.setCharacterPose(.neutral, on: object) }
        SceneFeedback.appear(object)
        objects.append(ObjectSummary(id: id, name: name, source: model.source, recipe: model.recipe))
        selectObject(id)
        objectNote = model.note
        documentChanged()
        sceneEdited()
    }

    func duplicateSelectedObject() {
        guard canAddObjects, let summary = selectedObject, let object = workspace.object(withID: summary.id) else { return }
        animator.pause()
        checkpoint()
        let id = ObjectID()
        let name = uniqueObjectName(summary.name)
        let copy = workspace.duplicate(object, id: id)
        copy.name = name
        workspace.setHold(nil, on: copy)
        applyLookTarget(to: copy, id: id)
        SceneFeedback.appear(copy)
        objects.append(ObjectSummary(id: id, name: name, source: summary.source, recipe: summary.recipe))
        selectObject(id)
        documentChanged()
        sceneEdited()
    }

    func deleteSelectedObject() {
        guard allowsEditing(selectedObjectID), let id = selectedObjectID, let object = workspace.object(withID: id) else { return }
        animator.pause()
        checkpoint()
        workspace.remove(object, animated: true)
        objects.removeAll { $0.id == id }
        // Whatever this character was holding drops, and so does this object if it was held.
        for (prop, hold) in holds where prop == id || hold.character == id {
            if let entity = workspace.object(withID: prop) { workspace.setHold(nil, on: entity) }
        }
        animator.walkers.remove(id)
        // Nobody keeps looking at it, and it stops looking at anything.
        for (looker, target) in lookTargets where looker == id || target == id {
            lookTargets[looker] = nil
            if let entity = workspace.object(withID: looker) { applyLookTarget(to: entity, id: looker) }
        }
        selectObject(nil)
        // The object leaves every keyframe it was in, so those keyframes have changed.
        keyframesChanged(animator.removeObject(id))
        documentChanged()
    }

    var canRecolorSelectedObject: Bool { (selectedObject?.recipe.canRecolor ?? false) && !isSelectedObjectProtected }

    /// Recolors the selected object in place. Its name follows if it still has the
    /// automatic name (such as "Red House"); a custom name is kept.
    func recolorSelectedObject(_ color: String?) {
        guard let summary = selectedObject, summary.recipe.canRecolor, allowsEditing(summary.id),
              summary.recipe.colorName != color,
              let object = workspace.object(withID: summary.id)
        else { return }
        let recipe = summary.recipe.recolored(color)
        guard let content = recipe.makeEntity() else { return }

        checkpoint()
        rebuildContent(of: object, with: content, recipe: recipe)
        SceneFeedback.appear(object)
        let name = Self.isAutomaticName(summary.name, for: summary.recipe.defaultName)
            ? uniqueObjectName(recipe.defaultName ?? summary.name, excluding: summary.id)
            : summary.name
        object.name = name
        updateSummary(summary.id) { ObjectSummary(id: $0.id, name: name, source: $0.source, recipe: recipe) }
        workspace.showSelection(on: object)
        documentChanged()
    }

    /// Replaces the selected object with whatever the prompt describes, keeping its
    /// position, size, rotation, and keyframes.
    func replaceSelectedObject() async {
        guard canGenerateObject, let summary = selectedObject, allowsEditing(summary.id) else { return }
        let prompt = objectPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        animator.pause()
        isGeneratingObject = true
        objectError = nil
        defer { isGeneratingObject = false }

        do {
            let model = try await generationService.generateObject(prompt: prompt)
            guard let object = workspace.object(withID: summary.id) else { return }
            checkpoint()
            rebuildContent(of: object, with: model.entity, recipe: model.recipe)
            SceneFeedback.appear(object)
            let name = uniqueObjectName(model.displayName, excluding: summary.id)
            object.name = name
            updateSummary(summary.id) { ObjectSummary(id: $0.id, name: name, source: model.source, recipe: model.recipe) }
            workspace.showSelection(on: object)
            objectNote = model.note
            objectPrompt = ""
            documentChanged()
        } catch {
            objectError = error.localizedDescription
        }
    }

    func renameObject(_ id: ObjectID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let summary = objects.first(where: { $0.id == id }), summary.name != name else { return }
        checkpoint()
        workspace.object(withID: id)?.name = name
        updateSummary(id) { ObjectSummary(id: $0.id, name: name, source: $0.source, recipe: $0.recipe) }
        documentChanged()
    }

    private func updateSummary(_ id: ObjectID, _ change: (ObjectSummary) -> ObjectSummary) {
        guard let index = objects.firstIndex(where: { $0.id == id }) else { return }
        objects[index] = change(objects[index])
    }

    func selectObject(_ id: ObjectID?) {
        if id != selectedObjectID {
            endPoseDrag()
            poseEditor.selectJoint(nil)
            poseNote = nil
        }
        selectedObjectID = id
        workspace.showSelection(on: id.flatMap { workspace.object(withID: $0) })
    }

    /// Locks aren't part of what undo compares: an undo step is recorded only for real edits.
    private func withoutLocks(_ state: ProjectState) -> ProjectState {
        var state = state
        state.isSceneLocked = nil
        for index in state.objects.indices { state.objects[index].isLocked = nil }
        return state
    }

    func selectObject(containing entity: Entity) {
        if let object = workspace.object(containing: entity) {
            selectObject(workspace.objectID(of: object))
        }
    }

    /// Tells taps from grabs. Fed by the scene's manipulation events.
    @ObservationIgnored private var tapArbiter = ObjectTapArbiter()
    /// Where the pinched object was when the pinch began, so a tap can put it back exactly.
    @ObservationIgnored private var pinchStart: (object: ObjectID, transform: float4x4)?
    /// When the fingers let go of the current pinch. The manipulation ends a little later.
    @ObservationIgnored private var pinchRelease: (object: ObjectID, time: Date)?

    /// A tap on an object in the scene: one selects it, a deliberate double-tap also changes
    /// its color. The release of a grab, or a quick re-grab, never counts toward a double-tap.
    func objectTapped(_ entity: Entity, at time: Date = .now) {
        guard let object = workspace.object(containing: entity), let id = workspace.objectID(of: object),
              let kind = tapArbiter.gestureTap(on: id, at: time) else { return }
        handleTap(kind, on: object)
    }

    private func handleTap(_ kind: ObjectTapArbiter.TapKind, on object: Entity) {
        switch kind {
        case .single: selectObject(workspace.objectID(of: object))
        case .double: cycleColor(ofObjectContaining: object)
        }
    }

    /// Double-tap in the scene: selects the object and moves it to the next color, ending
    /// with its original colors before starting over. Objects that can't be recolored
    /// (imported models) are just selected.
    func cycleColor(ofObjectContaining entity: Entity) {
        selectObject(containing: entity)
        // Recoloring is a Customize edit; outside it a double-tap just selects.
        guard isCustomizing, let summary = selectedObject, summary.recipe.canRecolor, !isProtected(summary.id) else { return }
        recolorSelectedObject(Self.nextColor(after: summary.recipe.colorName))
    }

    /// The color after `current` in the swatch order; after the last, nil (original colors).
    static func nextColor(after current: String?) -> String? {
        let names = SampleObjectCatalog.colorNames
        guard let current, let index = names.firstIndex(of: current) else { return names.first }
        return index + 1 < names.count ? names[index + 1] : nil
    }

    /// Position snapping: a moved object lines up with nearby objects when let go close to
    /// one. Never changes its rotation. Remembered across launches.
    var isSnappingOn: Bool = UserDefaults.standard.object(forKey: "isSnappingOn") as? Bool ?? true {
        didSet { UserDefaults.standard.set(isSnappingOn, forKey: "isSnappingOn") }
    }

    /// Rotation snapping: the turn and tilt rings click onto 15° steps when close to one.
    /// Separate from position snapping. Remembered across launches.
    var isRotationSnappingOn: Bool = UserDefaults.standard.object(forKey: "isRotationSnappingOn") as? Bool ?? true {
        didSet { UserDefaults.standard.set(isRotationSnappingOn, forKey: "isRotationSnappingOn") }
    }

    /// Snapping is skipped while Option is held on a connected keyboard.
    var isSnappingBypassed: Bool { SnapBypass.isHeld }

    /// A selection handle moved to `point` (world space).
    func dragHandle(_ handle: Entity, to point: SIMD3<Float>) {
        guard !isSelectedObjectProtected else { return }
        if workspace.dragHandle(handle, to: point, snapping: isRotationSnappingOn && !isSnappingBypassed) != nil {
            animator.pause()
            checkpoint()
        }
    }

    /// A pinch on the base's edge moved to `point` (world space): spin the base.
    func dragTurntable(to point: SIMD3<Float>) {
        if workspace.dragTurntable(to: point) {
            animator.pause()
            checkpoint()
            hasSpunBase = true
        }
        baseTurnedAt = .now
    }

    /// When the base was last spun by hand, so its angle readout shows while it turns.
    private(set) var baseTurnedAt: Date?
    /// The base has been spun since the app opened, so its hint can step aside.
    private(set) var hasSpunBase = false

    // Pose Studio stage

    /// How far the Pose Studio's stage is turned, in degrees from the character's front
    /// (0..<360), and when it last moved.
    private(set) var poseStudioAngle: Double = 0
    private(set) var poseStudioTurnedAt: Date?
    /// The stage has been turned since the app opened, so its hint can step aside.
    private(set) var hasTurnedPoseStudio = false

    /// Turns the Pose Studio's stage (only the view; the character keeps its place in the scene).
    func turnPoseStudio(to radians: Float) {
        poseStudio.viewAngle = radians
        poseStudioAngle = Self.dialDegrees(radians)
        poseStudioTurnedAt = .now
        hasTurnedPoseStudio = true
    }

    /// An angle in radians as whole degrees, 0..<360.
    static func dialDegrees(_ radians: Float) -> Double {
        let degrees = (Double(radians) * 180 / .pi).rounded()
        let wrapped = degrees.truncatingRemainder(dividingBy: 360)
        return wrapped < 0 ? wrapped + 360 : (wrapped == 360 ? 0 : wrapped)
    }

    /// A pinch on the base's move handle moved to `point` (world space): slide the set.
    func dragBase(to point: SIMD3<Float>) {
        if workspace.dragBase(to: point, keepingHeight: tablePlacement == .onTable) {
            animator.pause()
        }
    }

    func endBaseDrag() {
        workspace.endBaseDrag()
        tableAnchoring.baseWasMoved()
    }

    func endTurntableDrag() {
        workspace.endTurntableDrag()
        baseTurnedAt = .now
        // Saves once any coasting stops.
        sceneEdited()
    }

    func endHandleDrag() {
        workspace.endHandleDrag()
        sceneEdited()
    }

    /// The user grabbed an object: stop playback so it doesn't fight their hands.
    func manipulationBegan(on entity: Entity, at time: Date = .now) {
        if let object = workspace.object(containing: entity), let id = workspace.objectID(of: object), isProtected(id) {
            protectedObjectTouched(entity)
            return
        }
        animator.pause()
        checkpoint()
        selectObject(containing: entity)
        if let object = workspace.object(containing: entity), let id = workspace.objectID(of: object) {
            tapArbiter.pinchBegan(on: id, at: time, position: object.position(relativeTo: nil), scale: object.scale.x,
                                  viewer: SpatialTrackingService.shared.viewerTransform.map {
                                      SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z)
                                  })
            pinchStart = (id, object.transformMatrix(relativeTo: nil))
            pinchRelease = nil
        }
        workspace.beginMove(of: entity)
    }

    /// The object moved or resized in the hand.
    func manipulationUpdated(on entity: Entity) {
        workspace.clampScale(of: entity)
        if let object = workspace.object(containing: entity), let id = workspace.objectID(of: object) {
            tapArbiter.pinchMoved(on: id, position: object.position(relativeTo: nil), scale: object.scale.x)
        }
        workspace.updateMove(of: entity, snapping: isSnappingOn && !isSnappingBypassed)
        workspace.keepAboveSurface(entity)
    }

    /// The user let go of an object: it lands on the previewed alignment, if any. A held
    /// object keeps its new place in the hand.
    /// The fingers let go. The tap is timed from here, not from the end of the manipulation.
    func manipulationReleased(on entity: Entity, at time: Date = .now) {
        if let object = workspace.object(containing: entity), let id = workspace.objectID(of: object) {
            pinchRelease = (id, time)
        }
    }

    func manipulationEnded(on entity: Entity, at time: Date = .now) {
        // A quick pinch that didn't really move is a tap; a second one soon after changes the color.
        var tap: ObjectTapArbiter.TapKind?
        if let object = workspace.object(containing: entity), let id = workspace.objectID(of: object) {
            let released = pinchRelease.flatMap { $0.object == id ? $0.time : nil } ?? time
            tap = tapArbiter.pinchEnded(on: id, at: released)
            // A tap never moves anything: undo the jitter the pinch carried the object through.
            if tap != nil, let start = pinchStart, start.object == id {
                object.setTransformMatrix(start.transform, relativeTo: nil)
            }
        }
        pinchStart = nil
        pinchRelease = nil
        workspace.endMove(of: entity, snapping: tap == nil && isSnappingOn && !isSnappingBypassed)
        if let tap, let object = workspace.object(containing: entity) {
            handleTap(tap, on: object)
        }
        guard let object = workspace.object(containing: entity),
              var hold = workspace.hold(of: object), let wrist = HeldProps.wrist(for: hold, near: object) else { return }
        hold.offset = CodableTransform(HeldProps.offset(of: object, from: wrist))
        workspace.setHold(hold, on: object)
        poseEditor.poseChanged()
    }

    // Held objects

    /// Objects characters are holding right now, by object. The scene is the record: during
    /// playback, objects go in and out of hands as the keyframes say.
    var holds: [ObjectID: Hold] {
        observePoseChanges()
        return workspace.currentHolds()
    }

    /// "Mannequin's right hand", for the selected object's row.
    func holderDescription(of id: ObjectID) -> String? {
        guard let hold = holds[id], let character = objects.first(where: { $0.id == hold.character }) else { return nil }
        return "\(character.name)'s \(hold.hand.name.lowercased())"
    }

    /// Puts the selected object in a character's hand. It follows the hand through every
    /// pose and keyframe until it's let go.
    func putSelectedObject(in hand: Hand, of characterID: ObjectID) {
        guard let summary = selectedObject, summary.recipe.characterKind == nil, summary.id != characterID,
              allowsEditing(summary.id), allowsEditing(characterID),
              let prop = workspace.object(withID: summary.id), let character = workspace.object(withID: characterID),
              let rig = CharacterBuilder.rig(in: character), let wrist = CharacterBuilder.joints(in: rig)[hand.wrist]
        else { return }
        animator.pause()
        checkpoint()
        setHandShape(.grip, for: hand, ofCharacter: characterID)
        let offset = HeldProps.grip(prop, in: wrist)
        workspace.setHold(Hold(character: characterID, hand: hand, offset: CodableTransform(offset)), on: prop)
        poseEditor.poseChanged()
        exports.invalidate()
        documentChanged()
        sceneEdited()
    }

    /// The selected object leaves the hand holding it and drops to whatever is below.
    func letGoOfSelectedObject() {
        guard let id = selectedObjectID, holds[id] != nil, allowsEditing(id), let prop = workspace.object(withID: id) else { return }
        animator.pause()
        checkpoint()
        if let hold = holds[id] {
            setHandShape(.relaxed, for: hold.hand, ofCharacter: hold.character, onlyIf: .grip)
        }
        workspace.setHold(nil, on: prop)
        poseEditor.poseChanged()
        exports.invalidate()
        documentChanged()
        sceneEdited()
    }

    // MARK: Locks

    /// Lock Scene: protects every object from being moved, turned, resized, recolored, posed,
    /// or deleted, and stops objects being added. Spinning the base, the timeline, playback,
    /// selecting things to look at them, and photos all still work. Saved with the project.
    private(set) var isSceneLocked = false

    /// Objects locked on their own (Lock Object). Kept when the scene lock goes on and off.
    /// Saved with the project.
    private(set) var lockedObjectIDs: Set<ObjectID> = []

    /// Goes up each time something locked is grabbed or edited, so the interface can point
    /// at the lock and the way to undo it.
    private(set) var lockNudge = 0

    /// The object locked on its own.
    func isObjectLocked(_ id: ObjectID) -> Bool { lockedObjectIDs.contains(id) }

    /// Can't be edited right now: locked on its own, or the whole scene is.
    func isProtected(_ id: ObjectID) -> Bool { isSceneLocked || lockedObjectIDs.contains(id) }

    var isSelectedObjectProtected: Bool { selectedObjectID.map(isProtected) ?? false }

    /// The selected object can be changed.
    var canEditSelectedObject: Bool { selectedObjectID != nil && !isSelectedObjectProtected }

    func setSceneLocked(_ locked: Bool) {
        guard locked != isSceneLocked else { return }
        if locked { flushAutoSave() }
        isSceneLocked = locked
        applyLocks()
        documentChanged()
    }

    func toggleSceneLock() { setSceneLocked(!isSceneLocked) }

    /// Locks or unlocks one object. Its lock is kept whatever the scene lock does.
    func setObjectLocked(_ id: ObjectID, _ locked: Bool) {
        guard objects.contains(where: { $0.id == id }), locked != lockedObjectIDs.contains(id) else { return }
        if locked {
            flushAutoSave()
            lockedObjectIDs.insert(id)
        } else {
            lockedObjectIDs.remove(id)
        }
        applyLocks()
        documentChanged()
    }

    func toggleSelectedObjectLock() {
        guard let id = selectedObjectID else { return }
        setObjectLocked(id, !isObjectLocked(id))
    }

    /// Someone tried to grab or change something protected: select it so its lock (and the
    /// way to unlock it) shows, and nudge the interface.
    func protectedObjectTouched(_ entity: Entity) {
        guard let object = workspace.object(containing: entity), let id = workspace.objectID(of: object),
              isProtected(id) else { return }
        if selectedObjectID != id { selectObject(id) }
        lockNudge += 1
        SoundEffects.play(.tick, on: object, gain: -18, pitchVariation: 0)
    }

    /// Points at the lock without changing anything (an edit was tried on something locked).
    func nudgeLock() {
        lockNudge += 1
    }

    /// Returns true if the object can be edited; otherwise nudges the lock and returns false.
    private func allowsEditing(_ id: ObjectID?) -> Bool {
        guard let id else { return false }
        guard isProtected(id) else { return true }
        lockNudge += 1
        return false
    }

    /// Adding objects is editing the scene, so it waits for the scene to be unlocked.
    var canAddObjects: Bool { !isSceneLocked }

    /// Makes every object's interaction match its lock: protected objects can still be
    /// selected for a look, but not grabbed.
    private func applyLocks() {
        for object in workspace.objects {
            guard let id = workspace.objectID(of: object) else { continue }
            workspace.setLocked(isProtected(id), on: object)
        }
        workspace.showSelection(on: selectedObjectID.flatMap { workspace.object(withID: $0) })
    }

    // MARK: Backdrops

    /// The backdrops shots can use: the sky, neutral tones, and the project's imported images.
    let backdrops = BackdropLibrary()
    private(set) var isLoadingBackground = false
    private(set) var backgroundError: String?

    /// The current shot's backdrop as it renders (the project's, if the shot hasn't chosen
    /// one). Nil only while the built-in sky is being painted.
    var background: BackdropImage? { backdrops.resolve(shotCamera.backdrop)?.image }

    /// The current shot's backdrop choice, with the project's filled in.
    var currentBackdrop: ShotBackdrop { shotCamera.backdrop ?? ShotBackdrop(backdrops.projectDefault) }

    /// The render input for a composition's backdrop (nil for the project's).
    func renderBackdrop(for shot: ShotCamera?) -> CompositionRenderer.Backdrop? {
        backdrops.renderBackdrop(for: shot?.backdrop)
    }

    func loadDefaultBackgroundIfNeeded() async {
        await prepareBuiltInSky()
    }

    /// Paints the built-in sky once, so shots that use it (and the project default) can render.
    func prepareBuiltInSky() async {
        guard backdrops.sky == nil, !isLoadingBackground else { return }
        isLoadingBackground = true
        defer { isLoadingBackground = false }

        let image = await Task.detached(priority: .userInitiated) {
            SkyBackdropRenderer.makeSkyImage()
        }.value

        guard let image else {
            backgroundError = "The built-in sky couldn't be created."
            return
        }
        backdrops.setSky(BackdropImage(name: "Sky", source: .builtInSky, image: image))
    }

    /// Imports an image (from Photos) into the project and uses it for the current shot.
    func importBackground(data: Data, name: String, source: BackdropImage.Source) async {
        isLoadingBackground = true
        defer { isLoadingBackground = false }

        do {
            let image = try await Task.detached(priority: .userInitiated) {
                try BackdropImageLoader.prepare(data)
            }.value
            useImportedBackdrop(BackdropImage(name: name, source: source, image: image))
        } catch {
            backgroundError = error.localizedDescription
        }
    }

    /// Imports an image file into the project and uses it for the current shot.
    func importBackground(fileAt url: URL) async {
        isLoadingBackground = true
        defer { isLoadingBackground = false }

        do {
            let image = try await Task.detached(priority: .userInitiated) {
                try BackdropImageLoader.prepare(fileAt: url)
            }.value
            let name = url.deletingPathExtension().lastPathComponent
            useImportedBackdrop(BackdropImage(name: name, source: .files, image: image))
        } catch {
            backgroundError = error.localizedDescription
        }
    }

    func reportBackgroundError(_ message: String) {
        backgroundError = message
    }

    private func useImportedBackdrop(_ image: BackdropImage) {
        let id = backdrops.add(image)
        backgroundError = nil
        chooseBackdrop(.image(id))
        // The image is part of the project now, even if the choice is later undone.
        documentChanged()
    }

    /// Uses a backdrop for the current shot, centered. Undoable; saved into the shot like the
    /// rest of its camera (Update, Done, or a photo).
    func chooseBackdrop(_ source: ShotBackdrop.Source) {
        guard !capture.isRendering else { return }
        guard shotCamera.backdrop == nil || currentBackdrop.source != source || currentBackdrop.isFramingAdjusted
        else { return }
        beginShotCameraEdit()
        shotCamera.backdrop = ShotBackdrop(source)
        backgroundError = nil
    }

    /// Zoom into the backdrop image (1 fills the frame). Call `beginShotCameraEdit` when a
    /// slider drag starts, so the drag undoes as one change.
    var backdropZoom: Float {
        get { currentBackdrop.zoom }
        set {
            var backdrop = currentBackdrop
            backdrop.zoom = min(max(newValue, ShotBackdrop.zoomRange.lowerBound), ShotBackdrop.zoomRange.upperBound)
            shotCamera.backdrop = backdrop
        }
    }

    /// Which part of the backdrop image shows, -1 to 1 on each axis.
    var backdropOffset: SIMD2<Float> {
        get { currentBackdrop.offset }
        set {
            var backdrop = currentBackdrop
            backdrop.offset = simd_clamp(newValue, SIMD2(repeating: -1), SIMD2(repeating: 1))
            shotCamera.backdrop = backdrop
        }
    }

    /// Back to filling the frame, centered.
    func resetBackdropFraming() {
        guard currentBackdrop.isFramingAdjusted else { return }
        beginShotCameraEdit()
        shotCamera.backdrop = ShotBackdrop(currentBackdrop.source)
    }

    /// Opening a project: its imported images, and the backdrop its shots use until they choose
    /// one (the single backdrop it had before shots chose their own). Images nothing refers to
    /// any more are let go here, while there's no undo history that could bring them back.
    private func restoreBackdrops(_ loaded: ProjectStore.LoadedProject) {
        backdrops.reset()
        let saved = loaded.saved
        let entries = (saved.backdropImages ?? []) + [saved.backdrop].compactMap { $0 }
        for entry in entries.reversed() {
            guard let id = entry.fileID, let image = loaded.backdropImages[id],
                  backdrops.image(for: .image(id)) == nil else { continue }
            backdrops.add(BackdropImage(name: entry.name, source: entry.source, image: image), id: id)
        }
        if let id = saved.backdrop?.fileID, loaded.backdropImages[id] != nil {
            backdrops.projectDefault = .image(id)
        }
        var used = Set<UUID>()
        func note(_ shot: ShotCamera?) {
            if case .image(let id)? = shot?.backdrop?.source { used.insert(id) }
        }
        saved.state.keyframes.forEach { note($0.shot) }
        saved.state.photos.forEach { note($0.shot) }
        note(saved.state.shotCamera)
        if case .image(let id) = backdrops.projectDefault { used.insert(id) }
        // A few recent imports stay on hand to choose again, even if no shot uses them now.
        backdrops.imported.prefix(4).forEach { used.insert($0.id) }
        backdrops.keepOnly(used)
    }

    // MARK: Capture

    typealias CaptureStatus = CaptureController.Status

    /// The capture camera's settings, self-timer, and rendering. AppModel files what it shoots.
    let capture: CaptureController
    /// Re-renders keyframe photos when their keyframes change.
    let photoSync: PhotoSyncController

    // MARK: Shot camera (state; behavior in AppModel+ShotCamera.swift)

    /// The shot camera as it's placed now, in the set's space. Selecting a shot puts its saved
    /// composition here; changes stay here until Update (or Done, or a photo) saves them into
    /// the selected shot. Undoable and saved with the project.
    var shotCamera: ShotCamera {
        didSet { shotCameraDidChange(from: oldValue) }
    }

    /// A short note about the last camera action, such as where Use My View put it.
    var shotCameraNotice: String?

    /// The aim drag in progress (dragging the framing guide), from where it started.
    @ObservationIgnored var shotAimDrag: ShotAimDrag?

    /// The timeline's camera the last time it was applied, and for which shot. When the
    /// timeline is applied again with the same camera (such as after toggling Hold), any
    /// unsaved camera change is left alone.
    @ObservationIgnored var lastAppliedShot: (keyframe: Keyframe.ID?, shot: ShotCamera)?
    /// True while the camera is following the timeline (playback, choosing a shot): those
    /// moves aren't edits, so they don't mark the project changed.
    @ObservationIgnored var isFollowingTimeline = false

    /// The live preview of what the shot camera sees.
    let shotPreview = ShotPreviewController()

    /// Rule-of-thirds lines over the live preview. A guide only; never in photos. Remembered
    /// across launches.
    var showsThirds: Bool = UserDefaults.standard.object(forKey: "showsThirds") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsThirds, forKey: "showsThirds") }
    }

    /// Every photo taken this session.
    let photos = PhotoLibrary()
    /// The photo shown large in the Capture tab.
    var selectedLibraryPhotoID: CapturedPhoto.ID?

    // Settings are saved with the project, so changing one marks it changed.

    /// The shot camera's lens. Changing it changes the shot camera (saved into the selected
    /// shot with Update or Done).
    var captureLens: CaptureLens {
        get { shotCamera.lens }
        set { shotCamera.lens = newValue }
    }

    /// Frame shape, lens blur, and film grade for new captures. The frame shape belongs to the
    /// shot camera, so each shot keeps its own.
    var captureLook: CaptureLook {
        get { capture.look }
        set {
            guard newValue != capture.look else { return }
            capture.look = newValue
            if newValue.format != shotCamera.format { shotCamera.format = newValue.format }
            documentChanged()
        }
    }

    var captureLighting: LightingPreset {
        get { capture.lighting }
        set { capture.lighting = newValue; documentChanged() }
    }

    /// Light the diorama in the headset with the capture lighting, instead of the room's.
    var isLightingPreviewOn: Bool {
        get { capture.isLightingPreviewOn }
        set { capture.isLightingPreviewOn = newValue }
    }

    /// When a keyframe changes, re-render its photos from their saved angles instead of
    /// moving them to the library.
    var keepPhotosInSync: Bool {
        get { photoSync.isOn }
        set { photoSync.isOn = newValue }
    }

    var isCapturing: Bool { capture.isCapturing }
    var isSavingCapture: Bool { capture.isSavingToPhotos }
    var isRenderingPreview: Bool { capture.isRenderingPreview }
    var isUpdatingPhotos: Bool { photoSync.isUpdating }
    var captureStatus: CaptureStatus? { capture.status }

    /// Applies (or removes) the in-headset lighting preview to match the current settings.
    func updateLightingPreview() {
        capture.isSpaceOpen = immersiveSpaceState == .open
        capture.refreshLightingPreview()
    }

    /// A camera where the viewer is standing, looking where they look. Only Use My View reads
    /// it, once; photos are always taken from the shot camera.
    func viewerCamera() -> CaptureCamera {
        capture.viewerCamera()
    }

    /// The shot camera's model and guides show while composing (and while a photo is on its
    /// way). The rest of the time the set stays clear for exploring.
    var isShotCameraVisible: Bool {
        guard immersiveSpaceState == .open else { return false }
        return isComposingShot || capture.isBusy
    }

    var canCapture: Bool {
        background != nil && !capture.isBusy
    }

    var selectedLibraryPhoto: CapturedPhoto? {
        photos.photo(selectedLibraryPhotoID) ?? photos.photos.last
    }

    /// The keyframe a photo taken right now would attach to, and its number: the selected
    /// keyframe, since edits auto-save into it. Nothing while playing or between keyframes.
    var captureTarget: (keyframe: Keyframe, number: Int)? {
        guard !animator.isPlaying,
              let keyframe = animator.selectedKeyframe,
              let number = animator.number(of: keyframe.id)
        else { return nil }
        return (keyframe, number)
    }

    /// Takes the photo from the shot camera. It holds still on its own, so there's no timer.
    func startCapture() {
        guard canCapture else { return }
        capture.startCountdown { [weak self] in await self?.captureComposition() }
    }

    /// Stops the self-timer.
    func cancelCapture() {
        capture.cancelCountdown()
    }

    /// From the Animate tab: take a photo of the selected keyframe, staying on that tab.
    func takePhotoForSelectedKeyframe() {
        guard animator.selectedKeyframe != nil else { return }
        startCapture()
    }

    /// A small full-quality render from the shot camera with the current settings, including
    /// lens blur (which the live preview leaves out). Nil if it can't render.
    func renderCameraPreview() async -> UIImage? {
        guard let backdrop = renderBackdrop(for: shotCamera) else { return nil }
        return await capture.renderPreview(from: workspace.captureCamera(for: shotCamera), backdrop: backdrop)
    }

    /// Takes the photo and files it: on the selected keyframe, or in the library.
    private func captureComposition() async {
        guard !capture.isRendering else { return }
        checkpoint()
        // Decide the keyframe at the moment the shutter fires, and make sure it holds
        // exactly what's being photographed.
        let target = captureTarget
        if target != nil { autoSaveSelectedKeyframe() }
        // The composition at the moment the shutter fires, and its backdrop as it renders.
        let composition = shotCamera
        guard let backdrop = renderBackdrop(for: composition) else { return }
        do {
            let shot = try await capture.shoot(from: workspace.captureCamera(for: composition), backdrop: backdrop)
            guard let photo = photos.add(shot.image, lens: shot.lens, keyframe: target?.keyframe.id, camera: shot.camera,
                                         lighting: shot.lighting, look: shot.look, shot: composition) else {
                capture.status = .failed("The capture couldn't be saved.")
                return
            }
            // The photo is this shot's composition now: save it into the shot. The shot's earlier
            // takes are left as they are: each keeps (and re-renders from) its own framing, so
            // they stay real alternates. Update is what re-frames every take to the shot's camera.
            if let target, animator.timeline.keyframe(target.keyframe.id) != nil {
                animator.setShot(composition, for: target.keyframe.id)
                markShotApplied(composition, keyframe: target.keyframe.id)
            }
            selectedLibraryPhotoID = photo.id
            if let target {
                // The newest photo becomes the shot's picture in the storyboard; earlier ones stay
                // with the shot and can be chosen again.
                photos.setPrimary(photo)
                focusedKeyframePhotoID = photo.id
                capture.status = .attached(keyframeNumber: target.number)
                // It shows in the camera's frame for a moment, then lands on its shot.
                workspace.shotCameraRig.showPhoto(shot.image)
                photoLanding = PhotoLanding(keyframeID: target.keyframe.id, count: (photoLanding?.count ?? 0) + 1)
                demoPhotoTaken()
            } else {
                capture.status = .libraryOnly
            }
            exports.invalidate()
            documentChanged()
        } catch {
            capture.status = .failed(error.localizedDescription)
        }
    }

    func saveSelectedPhotoToPhotos() async {
        guard let photo = selectedLibraryPhoto, let image = photos.image(for: photo) else { return }
        await capture.saveToPhotos(image)
    }

    func deletePhoto(_ photo: CapturedPhoto) {
        checkpoint()
        photos.delete(photo)
        if selectedLibraryPhotoID == photo.id { selectedLibraryPhotoID = nil }
        if focusedKeyframePhotoID == photo.id { focusedKeyframePhotoID = nil }
        capture.status = nil
        exports.invalidate()
        documentChanged()
    }

    // MARK: Keyframes and their photos

    /// The photo shown large in the Animate tab for the selected keyframe.
    var focusedKeyframePhotoID: CapturedPhoto.ID?

    /// The selected keyframe's photo to show: the one the person tapped, else its primary.
    var focusedKeyframePhoto: CapturedPhoto? {
        guard let keyframe = animator.selectedKeyframe else { return nil }
        if let focused = photos.photo(focusedKeyframePhotoID), focused.keyframeID == keyframe.id {
            return focused
        }
        return photos.primaryPhoto(for: keyframe.id)
    }

    func addKeyframe() {
        // The demo's new shot always follows its last panel, whichever one is showing.
        if demoStage == .intro, demoNewShot == nil { demoSkipIntroForNewShot() }
        if demoStep == .addShot, let last = animator.timeline.keyframes.last, animator.selectedKeyframeID != last.id {
            selectKeyframe(last)
        }
        // Finish saving edits into the current keyframe before starting a new one.
        checkpoint()
        keyframeNotice = nil
        let added = animator.addKeyframe()
        // A new shot starts from the camera as it's placed now.
        animator.setShot(shotCamera, for: added.id)
        markShotApplied(shotCamera, keyframe: added.id)
        SoundEffects.play(.tick, on: workspace.baseAnchor, gain: -12, pitchVariation: 0)
        focusedKeyframePhotoID = nil
        exports.invalidate()
        documentChanged()
    }

    /// A short message after a keyframe's photos were detached by a change.
    var keyframeNotice: String?
    /// The shot an edit was last saved into, and when, so the timeline can confirm it.
    var lastShotUpdate: (id: Keyframe.ID, at: Date)?
    @ObservationIgnored private var autoSaveTask: Task<Void, Never>?

    /// Call after any edit to the scene. Once held or falling objects settle, the
    /// arrangement is saved into the selected keyframe.
    func sceneEdited() {
        autoSaveTask?.cancel()
        autoSaveTask = Task { [weak self] in
            // Let gravity finish so the saved pose is where things come to rest (at most ~2 s).
            var settledChecks = 0
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                settledChecks = self.workspace.isSettled ? settledChecks + 1 : 0
                if settledChecks >= 2 { break }
            }
            guard !Task.isCancelled else { return }
            self?.autoSaveSelectedKeyframe()
            self?.autoSaveTask = nil
            self?.documentChanged()
        }
    }

    /// Saves the scene into the selected keyframe. If its pose changed, its photos no
    /// longer show it, so they're detached (they stay in the library).
    private func autoSaveSelectedKeyframe() {
        let wasOnKeyframe = animator.selectedKeyframeID != nil
        guard let changed = animator.saveSceneToSelectedKeyframe() else { return }
        lastShotUpdate = (changed, .now)
        // A shot added to hold a change between shots takes the camera as it's placed now.
        if !wasOnKeyframe, animator.timeline.keyframe(changed)?.shot == nil {
            animator.setShot(shotCamera, for: changed)
            markShotApplied(shotCamera, keyframe: changed)
        }
        if !wasOnKeyframe, let keyframe = animator.timeline.keyframe(changed),
           let number = animator.number(of: changed) {
            keyframeNotice = "Added \(shotName(number: number)) at \(keyframe.time.formatted(.number.precision(.fractionLength(1)))) s to hold your change."
            exports.invalidate()
        }
        keyframesChanged([changed])
    }

    /// Keyframes whose content changed. Their photos no longer show them, so they're
    /// re-rendered from their saved angles, or, if that's off or impossible (photos taken
    /// before angles were saved), taken off the shot (kept in the project's photos).
    /// - Parameter shotChanged: The shots' camera compositions changed, so every photo of them
    ///   is re-shot from the new composition (including ones taken before shot cameras).
    func keyframesChanged(_ keyframeIDs: [Keyframe.ID], shotChanged: Bool = false) {
        let (jobs, detached) = photoSync.prepare(keyframeIDs, timeline: animator.timeline, canRender: background != nil,
                                                 shotChanged: shotChanged)
        for (keyframe, count) in detached {
            if let number = animator.number(of: keyframe) {
                keyframeNotice = "\(shotName(number: number)) changed, so its \(count == 1 ? "photo no longer matches and was taken off it" : "\(count) photos no longer match and were taken off it"). Take a new photo for it."
            }
        }
        if !detached.isEmpty {
            if focusedKeyframePhotoID.flatMap({ photos.photo($0) })?.keyframeID == nil { focusedKeyframePhotoID = nil }
            exports.invalidate()
        }
        guard !jobs.isEmpty, background != nil else { return }
        Task {
            let replaced = await photoSync.rerender(jobs) { [backdrops] shot in backdrops.renderBackdrop(for: shot?.backdrop) }
            for (old, new) in replaced {
                if focusedKeyframePhotoID == old { focusedKeyframePhotoID = new }
                if selectedLibraryPhotoID == old { selectedLibraryPhotoID = new }
            }
            guard !replaced.isEmpty else { return }
            keyframeNotice = replaced.count == 1 ? "Updated 1 photo to match the change." : "Updated \(replaced.count) photos to match the change."
            exports.invalidate()
            documentChanged()
        }
    }

    var canRetakeFocusedPhoto: Bool {
        focusedKeyframePhoto?.camera != nil && background != nil && !capture.isBusy
    }

    /// Re-shoots the selected keyframe's shown photo from exactly the same spot, using the
    /// current lens and lighting. Replaces it in place (undo brings the old one back).
    func retakeFocusedPhoto() async {
        guard canRetakeFocusedPhoto, let photo = focusedKeyframePhoto,
              let camera = photo.camera, let keyframeID = photo.keyframeID else { return }
        checkpoint()
        guard let keyframe = animator.timeline.keyframe(keyframeID),
              let number = animator.number(of: keyframeID) else { return }
        let snapshot = workspace.snapshot(at: keyframe.poses, characterPoses: keyframe.characterPoses,
                                          keyframedObjects: animator.timeline.keyframedObjectIDs,
                                          holds: animator.timeline.heldProps(at: keyframe.time))
        do {
            let replacement: CapturedPhoto?
            if let saved = photo.shot {
                // A shot-camera photo is retaken from the framing it was taken with, so an
                // alternate take stays different from the shot's current camera.
                var look = captureLook
                look.format = saved.format
                guard let backdrop = renderBackdrop(for: saved) else { return }
                let shot = try await capture.retake(snapshot, from: workspace.captureCamera(for: saved), backdrop: backdrop,
                                                    look: look, keepsLens: true)
                replacement = photos.replace(photo, with: shot.image, camera: shot.camera, lighting: captureLighting,
                                             look: look, shot: saved)
            } else {
                guard var backdrop = renderBackdrop(for: nil) else { return }
                backdrop.pose = photo.backdropPose?.transform
                let shot = try await capture.retake(snapshot, from: camera, backdrop: backdrop)
                replacement = photos.replace(photo, with: shot.image, camera: shot.camera,
                                             lighting: captureLighting, look: captureLook)
            }
            guard let replacement else { return }
            focusedKeyframePhotoID = replacement.id
            selectedLibraryPhotoID = replacement.id
            capture.status = .retaken(keyframeNumber: number)
            exports.invalidate()
            documentChanged()
        } catch {
            capture.status = .failed(error.localizedDescription)
        }
    }

    /// Reorders the shots. Photos stay with their keyframes.
    func moveKeyframe(_ id: Keyframe.ID, to index: Int) {
        let keyframes = animator.timeline.keyframes
        guard let current = keyframes.firstIndex(where: { $0.id == id }), keyframes.indices.contains(index),
              current != index else { return }
        checkpoint()
        animator.moveKeyframe(id, to: index)
        exports.invalidate()
        documentChanged()
    }

    func deleteSelectedKeyframe() {
        guard let id = animator.selectedKeyframeID else { return }
        deleteKeyframe(id)
    }

    /// Deletes a keyframe; its photos move to the library. Its neighbor becomes selected.
    func deleteKeyframe(_ id: Keyframe.ID) {
        checkpoint()
        guard animator.deleteKeyframe(id) else { return }
        photos.detachPhotos(from: id)
        focusedKeyframePhotoID = nil
        keyframeNotice = nil
        exports.invalidate()
        documentChanged()
        // In the demo, deleting the one shot still waiting for a photo can leave the
        // activity complete, which finishes it.
        if demoStage != nil, demoStage != .intro, demoIntroTask == nil, !isPreparingDemoPhotos {
            demoPhotoTaken()
        }
    }

    /// Copies a keyframe's poses and notes into a new keyframe right after it. Photos stay
    /// with the original.
    func duplicateKeyframe(_ id: Keyframe.ID) {
        checkpoint()
        guard animator.duplicateKeyframe(id) != nil else { return }
        focusedKeyframePhotoID = nil
        keyframeNotice = nil
        exports.invalidate()
        documentChanged()
    }

    /// Call when a keyframe drag starts, so the whole drag undoes in one step.
    func beginRetimingKeyframe() {
        checkpoint()
    }

    /// Moves a keyframe along the timeline while it's dragged.
    func retimeKeyframe(_ id: Keyframe.ID, to time: TimeInterval) {
        if animator.selectedKeyframeID != id { focusedKeyframePhotoID = nil }
        if animator.retimeKeyframe(id, to: time) {
            exports.invalidate()
        }
    }

    func endRetimingKeyframe() {
        documentChanged()
    }

    /// Selects the previous or next keyframe.
    func stepKeyframe(forward: Bool) {
        flushAutoSave()
        keyframeNotice = nil
        keepUnsavedShotUndoable()
        animator.step(forward: forward)
        focusedKeyframePhotoID = nil
        capture.status = nil
    }

    /// The timeline window is showing.
    var isTimelineWindowOpen = false

    func selectKeyframe(_ keyframe: Keyframe) {
        flushAutoSave()
        keyframeNotice = nil
        if keyframe.id != animator.selectedKeyframeID { keepUnsavedShotUndoable() }
        animator.select(keyframe)
        focusedKeyframePhotoID = nil
        capture.status = nil
        documentChanged()
    }

    /// Play / Pause. Playing leaves the selected shot, so an unsaved camera change gets an undo
    /// step first, as it does when choosing another shot.
    func togglePlayback() {
        if !animator.isPlaying {
            flushAutoSave()
            keepUnsavedShotUndoable()
        }
        animator.togglePlayback()
    }

    func scrubTimeline(to time: TimeInterval, snapTolerance: TimeInterval = 0.03) {
        flushAutoSave()
        keepUnsavedShotUndoable()
        let previous = animator.selectedKeyframeID
        animator.scrub(to: time, snapTolerance: snapTolerance)
        if animator.selectedKeyframeID != previous {
            focusedKeyframePhotoID = nil
            keyframeNotice = nil
        }
    }

    /// Library: use a photo as a shot's picture in the storyboard.
    func usePhoto(_ photo: CapturedPhoto, forShot id: Keyframe.ID) {
        guard photo.keyframeID != id || !photos.isPrimary(photo) else { return }
        checkpoint()
        photos.assign(photo, to: id)
        exports.invalidate()
        documentChanged()
    }

    func setPrimaryPhoto(_ photo: CapturedPhoto) {
        checkpoint()
        photos.setPrimary(photo)
        exports.invalidate()
        documentChanged()
    }

    /// Saves a pending scene edit into the selected keyframe now, instead of waiting for
    /// objects to settle.
    func finishSceneEdit() {
        flushAutoSave()
    }

    /// Finishes a pending auto-save right away instead of waiting for objects to settle.
    func flushAutoSave() {
        guard autoSaveTask != nil else { return }
        autoSaveTask?.cancel()
        autoSaveTask = nil
        autoSaveSelectedKeyframe()
        // The cancelled task would have marked the project changed; do it here instead.
        documentChanged()
    }

    // MARK: Shot pictures

    /// What the storyboard shows for a shot: its photo, if it has one. Shots without a photo
    /// show a placeholder; rendering 3D previews of every shot on device was slow enough to
    /// freeze the interface.
    func storyboardImage(for id: Keyframe.ID) -> (image: UIImage, isPhoto: Bool)? {
        photos.primaryPhoto(for: id).map { ($0.thumbnail, true) }
    }

    // MARK: Export

    /// Export settings, progress, and the latest exported file.
    let exports = ExportController()

    /// How many keyframes have a primary photo, out of all keyframes.
    var slideshowCoverage: (withPhoto: Int, total: Int) {
        ExportController.coverage(of: animator.timeline.keyframes, photos: photos)
    }

    /// The animatic's camera move: each shot's saved camera composition, cutting between shots
    /// unless a shot asks the camera to move into the next.
    var animaticCameraPath: CameraPath {
        ExportController.cameraPath(for: animator.timeline, setToWorld: workspace.objectsContainer.transformMatrix(relativeTo: nil))
    }

    var canExportAnimatic: Bool {
        animator.timeline.canPlay && background != nil && !animaticCameraPath.isEmpty && !exports.isExporting
    }

    /// Exports an MP4 of each keyframe's primary photo, in timeline order.
    func exportSlideshow() async {
        flushAutoSave()
        await exports.exportSlideshow(keyframes: animator.timeline.keyframes, photos: photos, title: projectName,
                                      format: captureLook.format)
    }

    /// Renders the animation as video: objects move between keyframes while the camera
    /// glides between each keyframe's photo angle, using the current lighting and look.
    func exportAnimatic() {
        guard canExportAnimatic, let fallback = renderBackdrop(for: nil) else { return }
        flushAutoSave()
        animator.pause()
        let timeline = animator.timeline
        var look = captureLook
        if !exports.animaticDepthOfField { look.depthOfField = nil }
        // Each shot's own backdrop, resolved now so the export doesn't depend on later edits. It
        // sits behind the set as each frame's camera sees it, as in the photos.
        var resolved: [ShotBackdrop?: CompositionRenderer.Backdrop] = [:]
        for keyframe in timeline.keyframes {
            let backdrop = keyframe.shot?.backdrop
            if resolved[backdrop] == nil { resolved[backdrop] = backdrops.renderBackdrop(for: backdrop) }
        }
        let backdropAt: (TimeInterval) -> CompositionRenderer.Backdrop = { time in
            resolved[timeline.shot(at: time)?.backdrop] ?? fallback
        }
        exports.startAnimatic(.init(timeline: timeline, cameraPath: animaticCameraPath, backdrop: backdropAt,
                                    lighting: captureLighting, look: look, title: projectName, walkers: animator.walkers),
                              workspace: workspace)
    }

    func cancelAnimatic() {
        exports.cancelAnimatic()
    }

    /// Exports a CSV shot list: one row per keyframe with its camera settings and who's in it.
    func exportShotList() {
        flushAutoSave()
        exports.exportShotList(keyframes: animator.timeline.keyframes, photos: photos,
                               objectNames: Dictionary(uniqueKeysWithValues: objects.map { ($0.id, $0.name) }),
                               characterIDs: Set(characters.map(\.id)), title: projectName)
    }

    /// Exports a printable PDF with one numbered panel per keyframe.
    func exportStoryboardSheet() {
        flushAutoSave()
        exports.exportStoryboardSheet(keyframes: animator.timeline.keyframes, photos: photos, title: projectName,
                                      format: captureLook.format)
    }

    // MARK: Notes

    /// Shot notes for a keyframe. Saved, but typing isn't an undo step.
    func setShotType(_ shotType: ShotType?, forKeyframe id: Keyframe.ID) {
        guard animator.timeline.keyframe(id)?.shotType != shotType else { return }
        checkpoint()
        animator.setShotType(shotType, for: id)
        exports.invalidate()
        documentChanged()
    }

    /// Hold a keyframe's poses until the next keyframe and cut, instead of easing between them.
    func setHolds(_ holds: Bool, forKeyframe id: Keyframe.ID) {
        guard let keyframe = animator.timeline.keyframe(id), keyframe.holds != holds else { return }
        checkpoint()
        animator.setHolds(holds, for: id)
        exports.invalidate()
        documentChanged()
    }

    // MARK: Scenes and shot labels

    /// "1A", for lists, photos, and exports.
    func shotCode(_ id: Keyframe.ID) -> String {
        animator.timeline.label(of: id)?.code ?? "–"
    }

    /// The label of the shot with this 1-based number (as captures report it).
    func shotCode(number: Int) -> String {
        let keyframes = animator.timeline.keyframes
        guard keyframes.indices.contains(number - 1) else { return "\(number)" }
        return shotCode(keyframes[number - 1].id)
    }

    /// Where a shot sits in the storyboard, spelled out for headings and menus:
    /// "Scene 1 · Panel 2".
    func shotTitle(_ id: Keyframe.ID) -> String {
        animator.timeline.label(of: id)?.title ?? "Shot"
    }

    /// The same, for use in a sentence: "Scene 1, Panel 2".
    func shotName(_ id: Keyframe.ID) -> String {
        animator.timeline.label(of: id).map { "Scene \($0.scene), Panel \($0.panel)" } ?? "this shot"
    }

    func shotName(number: Int) -> String {
        let keyframes = animator.timeline.keyframes
        guard keyframes.indices.contains(number - 1) else { return "shot \(number)" }
        return shotName(keyframes[number - 1].id)
    }

    /// Starts a new scene with a new shot, holding the scene as it is now.
    func addScene() {
        addKeyframe()
        if let id = animator.selectedKeyframeID { animator.setStartsScene(true, for: id) }
        documentChanged()
    }

    func setStartsScene(_ starts: Bool, forKeyframe id: Keyframe.ID) {
        guard let index = animator.timeline.index(of: id), index > 0,
              animator.timeline.keyframes[index].startsScene != starts else { return }
        checkpoint()
        animator.setStartsScene(starts, for: id)
        exports.invalidate()
        documentChanged()
    }

    func setSceneTitle(_ title: String, forSceneContaining id: Keyframe.ID) {
        checkpoint()
        animator.setSceneTitle(title, forSceneContaining: id)
        exports.invalidate()
        documentChanged()
    }

    func setNote(_ note: String, forKeyframe id: Keyframe.ID) {
        animator.setNote(note, for: id)
        exports.invalidate()
        documentChanged()
    }

    func setDialogue(_ dialogue: String, forKeyframe id: Keyframe.ID) {
        animator.setDialogue(dialogue, for: id)
        exports.invalidate()
        documentChanged()
    }

    func setAction(_ action: String, forKeyframe id: Keyframe.ID) {
        animator.setAction(action, for: id)
        exports.invalidate()
        documentChanged()
    }

    // MARK: Demo guide

    /// How far the viewer has got through the prepared demo. The rest is in AppModel+Demo.swift.
    enum DemoStage: String {
        /// The shots haven't been played for the viewer yet.
        case intro
        /// The activity: add a shot, pose a character in it, and photograph it. Which step
        /// the viewer is on is worked out from the storyboard (see `demoStep`).
        case activity
        /// The viewer's shot has its photo, and the finished storyboard has been shown.
        case finished

        /// Reads a saved stage. Demos saved while the activity was posing to an outline
        /// ("pose", "photo") pick up at the activity.
        init(stored: String) {
            self = DemoStage(rawValue: stored) ?? (stored == "pose" || stored == "photo" ? .activity : .intro)
        }
    }

    /// Where the open demo is. Nil for every other project.
    var demoStage: DemoStage?
    /// The open demo's own shots, in the starter's order, so the ready-made photos stay with
    /// the right shots, and the viewer's new shot can be told apart from them.
    var demoShotIDs: [Keyframe.ID] = []
    /// The intro playback, while it runs.
    @ObservationIgnored var demoIntroTask: Task<Void, Never>?
    /// Rendering the demo's ready-made photos.
    var isPreparingDemoPhotos = false

    /// The last photo filed onto a shot, so its storyboard panel can pop.
    struct PhotoLanding: Equatable {
        let keyframeID: Keyframe.ID
        let count: Int
    }

    var photoLanding: PhotoLanding?

    // MARK: Undo

    private(set) var undoStack: [ProjectState] = []
    private(set) var redoStack: [ProjectState] = []
    private static let undoLimit = 50
    /// True while a snapshot is being applied, so the changes it makes aren't recorded.
    @ObservationIgnored private(set) var isRestoring = false

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Records the project as it is now, just before an edit, so the edit can be undone.
    func checkpoint() {
        guard !isRestoring else { return }
        // A pending auto-save belongs to the previous edit; finish it first.
        flushAutoSave()
        let state = currentState()
        if undoStack.last.map(withoutLocks) != withoutLocks(state) {
            undoStack.append(state)
            if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
        }
        redoStack.removeAll()
    }

    func undo() {
        flushAutoSave()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(currentState())
        restore(previous, restoresLocks: false)
        documentChanged()
    }

    func redo() {
        flushAutoSave()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(currentState())
        restore(next, restoresLocks: false)
        documentChanged()
    }

    // MARK: Snapshots

    /// The project's editable content as a value.
    func currentState() -> ProjectState {
        let objectStates: [ProjectState.Object] = objects.compactMap { summary in
            guard let entity = workspace.object(withID: summary.id) else { return nil }
            return ProjectState.Object(id: summary.id, name: summary.name, source: summary.source,
                                       recipe: summary.recipe, transform: CodableTransform(entity.transform),
                                       isVisible: entity.isEnabled, characterPose: workspace.characterPose(of: entity),
                                       hold: workspace.hold(of: entity), lookTarget: lookTargets[summary.id],
                                       walks: animator.walkers.contains(summary.id) ? true : nil,
                                       isLocked: lockedObjectIDs.contains(summary.id) ? true : nil)
        }
        let generatedBy: ModelSource? = if case .generated(let source) = base.origin { source } else { nil }

        return ProjectState(
            base: .init(name: base.name, recipe: baseRecipe, generatedBy: generatedBy, diameterCentimeters: baseWidth,
                        spinRadians: workspace.baseSpin),
            objects: objectStates,
            keyframes: animator.timeline.keyframes.map(ProjectState.KeyframeState.init),
            selectedKeyframeID: animator.selectedKeyframeID,
            photos: photos.photos.map {
                .init(id: $0.id, takenAt: $0.takenAt, lens: $0.lens, assignment: $0.assignment,
                      camera: $0.camera, lighting: $0.lighting, backdropPose: $0.backdropPose, look: $0.look,
                      shot: $0.shot)
            },
            primaryPhotoIDs: photos.primaryPhotoIDs,
            isSceneLocked: isSceneLocked ? true : nil,
            shotCamera: shotCamera
        )
    }

    /// Makes the scene, keyframes, and photo library match a snapshot.
    /// - Parameter restoresLocks: Take the snapshot's locks too (opening a project). Undo and
    ///   redo leave locks as they are: locking isn't an edit, so it isn't undone.
    private func restore(_ state: ProjectState, restoresLocks: Bool = true) {
        isRestoring = true
        defer { isRestoring = false }

        animator.pause()
        cancelCapture()
        autoSaveTask?.cancel()
        autoSaveTask = nil

        // Base
        if state.base.recipe != baseRecipe, let content = state.base.recipe.makeEntity() {
            workspace.setBase(content, size: Float(state.base.diameterCentimeters) / 100)
            baseRecipe = state.base.recipe
        }
        if let generatedBy = state.base.generatedBy {
            base = BaseSummary(name: state.base.name, origin: .generated(generatedBy))
        } else if case .baseTemplate(let name) = state.base.recipe, let template = BaseTemplate(rawValue: name) {
            base = BaseSummary(name: state.base.name, origin: .template(template))
        }
        baseWidth = state.base.diameterCentimeters
        workspace.setBaseSpin(state.base.spinRadians ?? 0)

        // Objects: remove ones that shouldn't exist, rebuild missing ones, then pose all.
        let wanted = Set(state.objects.map(\.id))
        for summary in objects where !wanted.contains(summary.id) {
            if let entity = workspace.object(withID: summary.id) { workspace.remove(entity) }
        }
        let currentRecipes = Dictionary(uniqueKeysWithValues: objects.map { ($0.id, $0.recipe) })
        var summaries: [ObjectSummary] = []
        for object in state.objects {
            let entity: Entity
            if let existing = workspace.object(withID: object.id) {
                entity = existing
                if currentRecipes[object.id] != object.recipe, let content = object.recipe.makeEntity() {
                    rebuildContent(of: existing, with: content, recipe: object.recipe, pose: object.characterPose)
                }
                existing.name = object.name
            } else if let content = object.recipe.makeEntity() {
                entity = workspace.addObject(content, name: object.name, id: object.id)
            } else {
                continue
            }
            entity.transform = object.transform.transform
            entity.isEnabled = object.isVisible
            if object.recipe.characterKind != nil {
                workspace.setCharacterPose(object.characterPose ?? .neutral, on: entity)
                poseEditor.poseChanged()
            }
            summaries.append(ObjectSummary(id: object.id, name: object.name, source: object.source, recipe: object.recipe))
        }
        objects = summaries
        lookTargets = Dictionary(uniqueKeysWithValues: state.objects.compactMap { object in object.lookTarget.map { (object.id, $0) } })
        animator.walkers = Set(state.objects.filter { $0.walks == true }.map(\.id))
        for summary in summaries {
            if let entity = workspace.object(withID: summary.id) {
                workspace.setHold(state.objects.first { $0.id == summary.id }?.hold, on: entity)
                applyLookTarget(to: entity, id: summary.id)
            }
        }
        if restoresLocks {
            isSceneLocked = state.isSceneLocked ?? false
            lockedObjectIDs = Set(state.objects.filter { $0.isLocked == true }.map(\.id))
        }
        applyLocks()
        let stillSelected = selectedObjectID.flatMap { workspace.object(withID: $0) } != nil
        selectObject(stillSelected ? selectedObjectID : nil)

        // Keyframes and photos
        animator.restore(state.keyframes.map(Keyframe.init), selecting: state.selectedKeyframeID)
        photos.restore(state.photos.map { (id: $0.id, assignment: $0.assignment) }, primaries: state.primaryPhotoIDs)

        // Shot cameras. Shots saved before shot cameras existed get a starting composition.
        animator.fillMissingShots { self.startingShot(for: $0) }
        let timelineShot = animator.selectedKeyframe?.shot ?? animator.timeline.shot(at: animator.playhead)
        shotCamera = state.shotCamera ?? timelineShot ?? .standard(baseRadius: workspace.baseRadius)
        markShotApplied(timelineShot ?? shotCamera, keyframe: animator.selectedKeyframeID)
        shotCameraNotice = nil

        focusedKeyframePhotoID = nil
        keyframeNotice = nil
        exports.invalidate()
        capture.status = nil
        if photos.photo(selectedLibraryPhotoID) == nil { selectedLibraryPhotoID = nil }
    }

    // MARK: Saving

    @ObservationIgnored private var saveTask: Task<Void, Never>?

    @ObservationIgnored private var hasUnsavedChanges = false
    /// Counts edits (including ones that aren't poses, such as colors), so the live preview
    /// knows to redraw.
    @ObservationIgnored private(set) var editRevision = 0

    /// Set when the open project couldn't be written to disk, and cleared by the next
    /// successful save. The changes stay in memory and are retried on every edit.
    private(set) var saveError: String?

    /// Call after any change worth keeping. Saves shortly after edits stop.
    func documentChanged() {
        editRevision &+= 1
        guard !isRestoring else { return }
        hasUnsavedChanges = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Writes the project to disk immediately (also used when the app goes to the background).
    /// Returns false if there were changes that couldn't be written; `saveError` says why.
    @discardableResult
    func saveNow() -> Bool {
        saveTask?.cancel()
        saveTask = nil
        flushAutoSave()
        guard hasUnsavedChanges, var info = currentProject else { return true }
        info.modified = .now
        // The list shows the first keyframe's primary photo, else the newest photo.
        info.coverPhotoID = animator.timeline.keyframes.lazy.compactMap { self.photos.primaryPhoto(for: $0.id)?.id }.first
            ?? photos.photos.last?.id
        info.shotCount = animator.timeline.keyframes.count
        // The project's default backdrop (for shots that haven't chosen one), and every imported image.
        var backdrop: ProjectStore.SavedProject.Backdrop?
        if case .image(let id) = backdrops.projectDefault, let image = backdrops.image(for: .image(id)) {
            backdrop = .init(name: image.name, source: image.source, fileID: id)
        }
        let images = backdrops.imported.map {
            ProjectStore.SavedProject.Backdrop(name: $0.image.name, source: $0.image.source, fileID: $0.id)
        }
        var state = currentState()
        state.photos += missingPhotos
        let project = ProjectStore.SavedProject(state: state, captureLens: captureLens,
                                                captureLighting: captureLighting, captureLook: captureLook,
                                                backdrop: backdrop, backdropImages: images.isEmpty ? nil : images)
        do {
            try ProjectStore.save(info, project: project, photos: photos.photos,
                                  backdropImages: Dictionary(uniqueKeysWithValues: backdrops.imported.map { ($0.id, $0.image.image) }))
            currentProject = info
            hasUnsavedChanges = false
            saveError = nil
            return true
        } catch {
            saveError = "Your latest changes couldn't be saved. \(error.localizedDescription)"
            return false
        }
    }

}

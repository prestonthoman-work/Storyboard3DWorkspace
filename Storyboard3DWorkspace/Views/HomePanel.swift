//
//  HomePanel.swift
//  Storyboard3DWorkspace
//

import SwiftUI

/// What the panel shows first: the selected shot and the characters in it. Everything here
/// works on the scene as it is; building and changing the set lives under Customize.
struct HomePanel: View {
    var body: some View {
        VStack(alignment: .leading, spacing: UI.sectionSpacing) {
            PanelScroll {
                DemoTaskCard()
                ShotCard()
                CharactersCard()
            }
            HintRow(hints: [
                ("arrow.trianglehead.2.clockwise.rotate.90", "Pinch the set's brass rim and drag to spin it"),
                ("rectangle.on.rectangle", "Choose a shot in the storyboard to jump to that moment"),
            ])
        }
    }
}

// MARK: - Shot

/// The selected shot: its picture, what editing does right now, and its details.
private struct ShotCard: View {
    @Environment(AppModel.self) private var appModel
    @State private var showsDetails = false

    var body: some View {
        let animator = appModel.animator

        VStack(alignment: .leading, spacing: 12) {
            header

            if let keyframe = animator.selectedKeyframe {
                ShotPicture(keyframeID: keyframe.id)
                ShotEditingStatus()
                DisclosureGroup(isExpanded: $showsDetails) {
                    ShotDetails(keyframe: keyframe)
                        .padding(.top, 10)
                } label: {
                    Label("Shot Details", systemImage: "text.alignleft")
                        .font(.callout.weight(.semibold))
                }
            } else if animator.timeline.keyframes.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("No shots yet. Arrange the set, then add a shot in the storyboard to save that moment.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    AddKeyframeButton(title: "Add First Shot")
                }
            } else {
                ShotEditingStatus()
            }
        }
        .padding(UI.sectionPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .platter()
    }

    @ViewBuilder
    private var header: some View {
        let animator = appModel.animator
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            switch animator.position {
            case .onKeyframe:
                if let keyframe = animator.selectedKeyframe {
                    Text(appModel.shotTitle(keyframe.id))
                        .font(.title2.weight(.bold).monospacedDigit())
                        .lineLimit(1)
                    if let shotType = keyframe.shotType {
                        Text(shotType.name)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text(keyframe.time.formatted(.number.precision(.fractionLength(1))) + " s")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            case .playing:
                Label("Playing", systemImage: "play.fill")
                    .font(.title3.weight(.semibold))
            case .between(let previous, let next):
                Text("Between \(appModel.shotName(number: previous)) and \(appModel.shotName(number: next))")
                    .font(.title3.weight(.semibold))
            case .empty:
                Text("Shots")
                    .font(.title3.weight(.semibold))
            }
        }
    }
}

/// Stands in for a shot that hasn't been photographed yet.
struct NoPhotoPlaceholder: View {
    var shotType: ShotType?
    /// Smaller text, for storyboard thumbnails.
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 4 : 8) {
            Image(systemName: "camera.viewfinder")
                .font(compact ? .title2 : .largeTitle)
                .foregroundStyle(.tertiary)
            Text(shotType.map { "\($0.name) · no photo yet" } ?? "No photo yet")
                .font(compact ? .caption2 : .callout)
                .foregroundStyle(.secondary)
        }
        .padding(8)
    }
}

/// A shot's picture: its photo, or a placeholder until it has one.
struct ShotPicture: View {
    @Environment(AppModel.self) private var appModel
    let keyframeID: Keyframe.ID
    /// Show this photo instead of the shot's primary.
    var photo: CapturedPhoto?

    var body: some View {
        let shown: (image: UIImage, isPhoto: Bool)? = photo.flatMap { photo in
            appModel.photos.image(for: photo).map { ($0, true) }
        } ?? appModel.storyboardImage(for: keyframeID)

        PhotoFrame(image: shown?.image) {
            NoPhotoPlaceholder(shotType: appModel.animator.timeline.keyframe(keyframeID)?.shotType)
        }
        .overlay(alignment: .bottomLeading) {
            if let shown {
                Label(shown.isPhoto ? "Photo" : "Preview", systemImage: shown.isPhoto ? "camera.fill" : "cube.transparent")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(10)
                    .help(shown.isPhoto ? "A photo you took for this shot" : "A preview of this moment. Take a photo to replace it.")
            }
        }
        .overlay {
            if appModel.isCapturing || appModel.isUpdatingPhotos {
                ProgressView(appModel.isCapturing ? "Developing…" : "Updating photo…")
                    .padding(14)
                    .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: UI.smallCorner))
            }
        }
        .animation(.smooth, value: shown?.image)
    }
}

/// One plain line on what editing does right now, and a brief confirmation when an edit is
/// saved into the shot.
struct ShotEditingStatus: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            content(now: context.date)
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let (text, symbol, tint) = describe(now: now)
        Label(text, systemImage: symbol)
            .font(.callout)
            .foregroundStyle(tint)
            .fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity)
            .animation(.snappy, value: text)
    }

    private func describe(now: Date) -> (String, String, Color) {
        let animator = appModel.animator
        switch animator.position {
        case .empty:
            return ("Arrange the set, then add your first shot.", "plus.diamond", .secondary)
        case .playing:
            return ("Playing the shots in order. Pause or choose a shot to stop.", "play.fill", .secondary)
        case .between:
            return ("Between shots. Choose a shot to jump to it, or change something to add a new shot here.",
                    "diamond", .orange)
        case .onKeyframe:
            guard let id = animator.selectedKeyframeID else { return ("", "diamond", .secondary) }
            if let update = appModel.lastShotUpdate, update.id == id, now.timeIntervalSince(update.at) < 2.5 {
                return ("Saved to \(appModel.shotName(id)).", "checkmark.circle.fill", .green)
            }
            if appModel.isSceneLocked {
                return ("The set shows this shot's moment. The scene is locked, so nothing will change.",
                        "lock.fill", .secondary)
            }
            return ("The set shows this shot's moment. Move or pose anything and this shot updates.",
                    "pencil.circle.fill", .secondary)
        }
    }
}

/// A shot's framing, dialogue, action, notes, how it moves into the next shot, and its photos.
private struct ShotDetails: View {
    @Environment(AppModel.self) private var appModel
    let keyframe: Keyframe

    var body: some View {
        @Bindable var appModel = appModel
        let keyframePhotos = appModel.photos.photos(for: keyframe.id)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                ShotTypeMenu(shotType: keyframe.shotType) {
                    appModel.setShotType($0, forKeyframe: keyframe.id)
                }
                Spacer(minLength: 8)
                Button(role: .destructive) {
                    withAnimation(.snappy) { appModel.deleteKeyframe(keyframe.id) }
                } label: {
                    Label("Delete Shot", systemImage: "trash")
                }
                .help("Delete this shot from the storyboard. Undo brings it back.")
            }

            TextField("Dialogue: what's said, if anything", text: Binding(
                get: { keyframe.dialogue },
                set: { appModel.setDialogue($0, forKeyframe: keyframe.id) }
            ), axis: .vertical)
            .lineLimit(1...3)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Dialogue")

            TextField("Action / Posing: what happens, how everyone is posed", text: Binding(
                get: { keyframe.action },
                set: { appModel.setAction($0, forKeyframe: keyframe.id) }
            ), axis: .vertical)
            .lineLimit(1...3)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Action and posing")

            ShotNotesField(keyframe: keyframe)

            if appModel.animator.timeline.keyframes.last?.id != keyframe.id {
                Picker("Into the next shot", selection: Binding(
                    get: { keyframe.holds },
                    set: { appModel.setHolds($0, forKeyframe: keyframe.id) })) {
                    Label("Glide", systemImage: "point.topleft.down.to.point.bottomright.curvepath").tag(false)
                    Label("Hold, then Cut", systemImage: "square.split.2x1").tag(true)
                }
                .pickerStyle(.segmented)
                .help("Glide moves everything smoothly to the next shot. Hold, then Cut keeps this pose until the next shot, then jumps to it.")
            }

            if keyframePhotos.count > 1 {
                ShotPhotoStrip(keyframeID: keyframe.id)
            }

            if let notice = appModel.keyframeNotice, !appModel.isUpdatingPhotos {
                StatusMessage(notice, symbol: "photo.on.rectangle")
            }

            Toggle("Re-shoot photos when this shot changes", isOn: $appModel.keepPhotosInSync)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .help("Re-render a shot's photos from their saved angles when you change it.")
        }
    }
}

/// Every photo of a shot; the starred one is its picture in the storyboard.
struct ShotPhotoStrip: View {
    @Environment(AppModel.self) private var appModel
    let keyframeID: Keyframe.ID

    var body: some View {
        let photos = appModel.photos.photos(for: keyframeID)
        VStack(alignment: .leading, spacing: 6) {
            Text("Photos of this shot. Choose the one the storyboard shows.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HorizontalStrip(spacing: 8) {
                ForEach(photos) { photo in
                    PhotoThumbnail(photo: photo,
                                   isSelected: photo.id == appModel.focusedKeyframePhoto?.id,
                                   isPrimary: appModel.photos.isPrimary(photo),
                                   width: 96) {
                        appModel.focusedKeyframePhotoID = photo.id
                        appModel.setPrimaryPhoto(photo)
                    }
                }
            }
        }
    }
}

/// Shot notes, typed or spoken. While listening, the words appear after what's already
/// written; switching shots stops listening.
struct ShotNotesField: View {
    @Environment(AppModel.self) private var appModel
    let keyframe: Keyframe

    @State private var dictation = VoiceDictation()
    /// The note as it was when dictation started; spoken words are added after it.
    @State private var noteBeforeDictation = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                TextField(dictation.isActive ? "Listening…" : "Notes: camera, timing, sound", text: Binding(
                    get: { keyframe.note },
                    set: { appModel.setNote($0, forKeyframe: keyframe.id) }
                ), axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)

                Button {
                    toggleDictation()
                } label: {
                    Label(dictation.isActive ? "Stop Dictation" : "Dictate Notes",
                          systemImage: dictation.isActive ? "stop.fill" : "mic.fill")
                        .symbolEffect(.pulse, isActive: dictation.state == .listening)
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .tint(dictation.isActive ? .red : nil)
                .help(dictation.isActive ? "Stop dictating" : "Speak your shot notes")
            }

            if case .failed(let message) = dictation.state {
                StatusMessage(message, kind: .warning)
            }
        }
        .onChange(of: keyframe.id) { dictation.stop() }
        .onDisappear { dictation.stop() }
    }

    private func toggleDictation() {
        if dictation.isActive {
            dictation.stop()
            return
        }
        let id = keyframe.id
        noteBeforeDictation = keyframe.note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            await dictation.start { spoken in
                let joined = noteBeforeDictation.isEmpty ? spoken : noteBeforeDictation + " " + spoken
                appModel.setNote(joined, forKeyframe: id)
            }
        }
    }
}

/// Picks how a shot is framed, in plain words.
struct ShotTypeMenu: View {
    let shotType: ShotType?
    let choose: (ShotType?) -> Void

    var body: some View {
        Menu {
            Picker("Shot Type", selection: Binding(get: { shotType }, set: choose)) {
                Text("None").tag(ShotType?.none)
                ForEach(ShotType.allCases) { type in
                    Label {
                        Text(type.name)
                        Text(type.hint)
                    } icon: {
                        Image(systemName: type.symbol)
                    }
                    .tag(ShotType?.some(type))
                }
            }
        } label: {
            Label(shotType?.name ?? "Framing", systemImage: shotType?.symbol ?? "camera.metering.center.weighted")
        }
        .help("How this shot is framed, printed on the storyboard")
    }
}

// MARK: - Characters

/// The characters in the scene. Tapping one opens its quick poses and the way into the Pose Studio.
private struct CharactersCard: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let characters = appModel.characters

        PanelSection("Characters", symbol: "figure.stand") {
            if !characters.isEmpty {
                Text("\(characters.count)").monospacedDigit().foregroundStyle(.secondary)
            }
        } content: {
            if characters.isEmpty {
                Text("No characters in this scene yet. Add one in Customize.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(characters) { character in
                        row(for: character)
                    }
                }
                Text("Tap a name for quick poses, or Pose to open it large and pose it with your hands. Pinch a character in the set to move it.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func row(for character: AppModel.ObjectSummary) -> some View {
        let isSelected = character.id == appModel.selectedObjectID
        let isProtected = appModel.isProtected(character.id)

        return VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 12) {
            Button {
                withAnimation(.snappy) { appModel.selectObject(isSelected ? nil : character.id) }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(.white.opacity(isSelected ? 0.18 : 0.08))
                        Image(systemName: character.recipe.characterKind?.symbol ?? "figure.stand")
                            .font(.title3)
                            .foregroundStyle(Color(uiColor: SampleObjectCatalog.color(named: character.recipe.colorName)
                                                   ?? CharacterBuilder.defaultColor(for: character.recipe.characterKind ?? .mannequin)))
                    }
                    .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(character.name)
                            .font(.headline)
                            .lineLimit(1)
                        if isProtected {
                            Label(appModel.isSceneLocked ? "Scene locked" : "Locked", systemImage: "lock.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        } else if isSelected {
                            Text("Selected in the set")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            ObjectLockButton(id: character.id)
        }
            // Quick poses for the selected character, and the Pose Studio for the details.
            if isSelected {
                VStack(spacing: 8) {
                    QuickPoseRow(characterID: character.id)
                    Button {
                        appModel.selectObject(character.id)
                        openWindow(id: PoseStudioView.windowID)
                    } label: {
                        Label("Pose", systemImage: "figure.walk.motion")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Pose \(character.name) in the Pose Studio")
                }
                .transition(.opacity)
            }
        }
        .padding(8)
        .background(isSelected ? AnyShapeStyle(.white.opacity(0.08)) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: UI.smallCorner, style: .continuous))
    }
}

/// Lock Object, as a small lock button: filled and orange while locked.
struct ObjectLockButton: View {
    @Environment(AppModel.self) private var appModel
    let id: ObjectID
    var showsTitle = false

    var body: some View {
        let isLocked = appModel.isObjectLocked(id)
        let name = appModel.objects.first { $0.id == id }?.name ?? "object"
        Button {
            withAnimation(.snappy) { appModel.setObjectLocked(id, !isLocked) }
        } label: {
            Label(isLocked ? "Unlock" : "Lock", systemImage: isLocked ? "lock.fill" : "lock.open")
                .contentTransition(.symbolEffect(.replace))
        }
        .labelStyle(showsTitle ? AnyLabelStyle(.titleAndIcon) : AnyLabelStyle(.iconOnly))
        .buttonBorderShape(showsTitle ? .capsule : .circle)
        .tint(isLocked ? .orange : nil)
        .help(isLocked ? "Unlock \(name) so it can be moved and edited" : "Lock \(name) so it can't be moved or edited by accident")
        .accessibilityLabel(isLocked ? "Unlock \(name)" : "Lock \(name)")
    }
}

/// Lets a label style be chosen at run time.
struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView

    init<S: LabelStyle>(_ style: S) {
        make = { AnyView(style.makeBody(configuration: $0)) }
    }

    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

// MARK: - Taking a photo

/// The camera, while taking a photo: which shot it's for, the shutter, and the camera's settings.
struct PhotoPanel: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        VStack(alignment: .leading, spacing: UI.sectionSpacing) {
            PanelScroll {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Take a Photo")
                            .font(.title2.weight(.bold))
                        Spacer(minLength: 8)
                        ShotChooser()
                    }
                    Text("Stand where the camera should be and frame the shot in the viewfinder. The photo becomes this shot's picture in the storyboard.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let keyframe = appModel.captureTarget?.keyframe {
                        ShotPicture(keyframeID: keyframe.id, photo: appModel.focusedKeyframePhoto)
                    }

                    HStack(spacing: 16) {
                        ShutterButton(size: 72)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(appModel.captureCountdown == nil ? "Press the shutter" : "Look at the set…")
                                .font(.headline)
                            Text("A 3-second timer lets you look back at the set before it fires.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    CaptureStatusLine()
                }
                .padding(UI.sectionPadding)
                .platter()

                PanelSection("Camera", symbol: "camera.aperture") {
                    CaptureControls()
                    Divider()
                    BackdropVisibilityControl()
                }

                if let keyframe = appModel.captureTarget?.keyframe, appModel.photos.photos(for: keyframe.id).count > 1 {
                    ShotPhotoStrip(keyframeID: keyframe.id)
                        .padding(UI.sectionPadding)
                        .platter()
                }
            }

            ActionBar {
                Spacer(minLength: 0)
                Button {
                    withAnimation(.smooth) { appModel.finishTakingPhoto() }
                } label: {
                    Label("Done", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .help("Put the camera away")
            }
        }
    }
}

/// Which shot the photo goes to, and a menu to choose another.
private struct ShotChooser: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        Menu {
            ForEach(appModel.animator.timeline.keyframes) { keyframe in
                Button {
                    appModel.selectKeyframe(keyframe)
                } label: {
                    Label(appModel.shotTitle(keyframe.id) + (keyframe.shotType.map { "  ·  \($0.name)" } ?? ""),
                          systemImage: appModel.photos.primaryPhoto(for: keyframe.id) == nil ? "rectangle" : "checkmark.rectangle")
                }
            }
        } label: {
            Label(appModel.captureTarget.map { "For \(appModel.shotTitle($0.keyframe.id))" } ?? "Choose a Shot",
                  systemImage: "rectangle.on.rectangle")
        }
        .disabled(appModel.captureCountdown != nil || appModel.isCapturing)
        .help("Choose the shot this photo is for. The set moves to that moment.")
    }
}

// MARK: - Customize

/// The detailed editing tools: the set (surface, size, backdrop, table) and objects (adding,
/// colors, proportions, holding). Locks still apply here; customizing never unlocks anything.
struct CustomizePanel: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        @Bindable var appModel = appModel

        VStack(alignment: .leading, spacing: UI.sectionSpacing) {
            HStack(spacing: 12) {
                Label("Customizing", systemImage: "slider.horizontal.3")
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.35), in: Capsule())
                Text("Editing tools are on. Done puts them away.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }

            if appModel.isSceneLocked {
                HStack(spacing: 12) {
                    StatusMessage("The scene is locked, so objects can't be added, moved, or changed.", kind: .warning,
                                  symbol: "lock.fill")
                    Button("Unlock Scene", systemImage: "lock.open") {
                        withAnimation(.snappy) { appModel.setSceneLocked(false) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize()
                }
            }

            Picker("Customize", selection: $appModel.customizeSection) {
                Label("Set", systemImage: "circle.circle").tag(AppModel.CustomizeSection.set)
                Label("Objects", systemImage: "cube").tag(AppModel.CustomizeSection.objects)
            }
            .pickerStyle(.segmented)

            switch appModel.customizeSection {
            case .set: SetPanel()
            case .objects: ObjectsPanel()
            }
        }
    }
}

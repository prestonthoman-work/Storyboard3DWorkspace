//
//  TimelineWindow.swift
//  Storyboard3DWorkspace
//

import SwiftUI

/// The storyboard, beside the control panel: every shot as a panel, three to a row, grouped
/// by scene and laid out like a classic storyboard sheet: the scene and panel number, the
/// picture, then boxes for Dialogue, Action / Posing, and Notes, typed right on the panel.
/// Above them, playback and a slim timeline.
///
/// Choosing a shot puts the whole set back to that moment: where everything stands and how
/// every character is posed. Changes then save into that shot; Add Shot keeps the set as it
/// is now as a new one. Less common controls (new scene, loop, present, export) are in More.
struct TimelineWindow: View {
    static let windowID = "timeline"

    @Environment(AppModel.self) private var appModel

    private var animator: KeyframeAnimator { appModel.animator }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            if animator.timeline.keyframes.isEmpty {
                emptyState
            } else {
                playback
                StoryboardSheet()
                ExportStatus()
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
        .frame(minWidth: 900, maxWidth: .infinity, minHeight: 560, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { appModel.isTimelineWindowOpen = true }
        .onDisappear { appModel.isTimelineWindowOpen = false }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Storyboard")
                    .font(.title2.weight(.bold))
                Text("Choose a shot to see that moment in the set.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            PlayButton()
            AddKeyframeButton()
                .keyboardShortcut("k", modifiers: [])
            MoreMenu()
        }
    }

    private var playback: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 16) {
                KeyframeTransport(showsShortcuts: true)
                Spacer(minLength: 8)
                ShotEditingStatus()
                    .frame(maxWidth: 520, alignment: .trailing)
            }
            TimelineTrack()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .platter()
    }

    private var emptyState: some View {
        EmptyState(symbol: "rectangle.split.2x2",
                   title: "No shots yet",
                   message: "Arrange the set, then add a shot to save that moment as Scene 1, Panel 1. Move things and add another, and playback glides between them.") {
            AddKeyframeButton(title: "Add First Shot")
                .controlSize(.large)
        }
    }
}

/// Play and Pause, labeled.
private struct PlayButton: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let animator = appModel.animator
        Button {
            appModel.togglePlayback()
        } label: {
            Label(animator.isPlaying ? "Pause" : "Play", systemImage: animator.isPlaying ? "pause.fill" : "play.fill")
                .frame(minWidth: 76)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(!animator.timeline.canPlay)
        .keyboardShortcut(.space, modifiers: [])
        .help(animator.timeline.canPlay ? "Play the shots in order (Space)" : "Add a second shot to play")
    }
}

/// Adds a shot after the selected one, holding the set as it is now.
struct AddKeyframeButton: View {
    @Environment(AppModel.self) private var appModel
    var title: String?

    var body: some View {
        Button {
            withAnimation(.snappy) { appModel.addKeyframe() }
        } label: {
            Label(title ?? "Add Shot", systemImage: "plus")
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .help("Save the set as it is now as a new shot after the selected one (K)")
    }
}

/// The less common storyboard controls.
private struct MoreMenu: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var animator = appModel.animator
        @Bindable var exports = appModel.exports

        Menu {
            Section {
                Toggle("Loop Playback", systemImage: "repeat", isOn: $animator.isLooping)
                Button("New Scene", systemImage: "rectangle.stack.badge.plus") {
                    withAnimation(.snappy) { appModel.addScene() }
                }
                .disabled(appModel.animator.timeline.keyframes.isEmpty)
                if appModel.demoStage != nil {
                    Button("Watch Again", systemImage: "arrow.counterclockwise") {
                        appModel.playDemoIntro()
                    }
                    .disabled(!appModel.animator.timeline.canPlay)
                }
                Button("Present Full Screen", systemImage: "play.rectangle") {
                    openWindow(id: StoryboardViewer.windowID)
                }
                .disabled(appModel.slideshowCoverage.withPhoto == 0)
                .help(appModel.slideshowCoverage.withPhoto == 0
                      ? "Take a photo for a shot first, then play the storyboard full screen"
                      : "Play the storyboard full screen, one photo per shot")
            }
            Menu("Export", systemImage: "square.and.arrow.up") {
                ExportItems()
            }
            .disabled(appModel.animator.timeline.keyframes.isEmpty || exports.isExporting)
        } label: {
            if exports.isExporting {
                ProgressView()
            } else {
                Label("More", systemImage: "ellipsis")
            }
        }
        .labelStyle(.iconOnly)
        .buttonBorderShape(.circle)
        .help("Loop, start a new scene, present full screen, or export")
    }
}

// MARK: Storyboard

/// The scenes, each a heading and its panels three to a row.
private struct StoryboardSheet: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let scenes = appModel.animator.timeline.scenes

        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 30) {
                    ForEach(scenes) { scene in
                        SceneSection(scene: scene)
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.automatic)
            // Keep the selected shot in view as playback moves through the shots.
            .onChange(of: appModel.animator.selectedKeyframeID) { _, id in
                guard let id else { return }
                withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

private struct SceneSection: View {
    @Environment(AppModel.self) private var appModel
    let scene: StoryboardScene

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 18, alignment: .top), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("SCENE \(scene.number)")
                    .font(.headline.weight(.heavy))
                    .tracking(1.6)
                SceneTitleField(scene: scene)
                Spacer(minLength: 8)
                Text(scene.shots.count == 1 ? "1 panel" : "\(scene.shots.count) panels")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Rectangle()
                .fill(.white.opacity(0.14))
                .frame(height: 1)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                ForEach(Array(scene.shots.enumerated()), id: \.element.id) { offset, keyframe in
                    StoryboardPanel(keyframe: keyframe, label: ShotLabel(scene: scene.number, shot: offset))
                        .id(keyframe.id)
                }
            }
        }
    }
}

/// The scene's title, edited in place, like "Kitchen, Night".
private struct SceneTitleField: View {
    @Environment(AppModel.self) private var appModel
    let scene: StoryboardScene
    @State private var title = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Add a scene title", text: $title)
            .font(.headline)
            .textFieldStyle(.plain)
            .focused($isFocused)
            .frame(maxWidth: 360)
            .onAppear { title = scene.title }
            .onChange(of: scene.title) { _, new in if !isFocused { title = new } }
            .onChange(of: isFocused) { _, focused in if !focused { commit() } }
            .onSubmit(commit)
            .accessibilityLabel("Scene \(scene.number) title")
    }

    private func commit() {
        guard title.trimmingCharacters(in: .whitespacesAndNewlines) != scene.title else { return }
        appModel.setSceneTitle(title, forSceneContaining: scene.id)
    }
}

/// One storyboard panel, like a printed storyboard sheet: SCENE and PANEL across the top,
/// the shot's picture (its photo, else a preview of the moment), then Dialogue,
/// Action / Posing, and Notes boxes to type in. The selected shot is outlined and marked
/// "Showing in set". The trash button deletes the shot (Undo brings it back).
private struct StoryboardPanel: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let keyframe: Keyframe
    let label: ShotLabel
    /// Photos that have landed on this shot while the storyboard was open, to pop for each.
    @State private var landings = 0

    var body: some View {
        // A plain value, for the landing pop's animation closure.
        let reduceMotion = reduceMotion
        let timeline = appModel.animator.timeline
        let index = timeline.index(of: keyframe.id) ?? 0
        let isSelected = keyframe.id == appModel.animator.selectedKeyframeID
        // While playing, the panel for the moment on screen lights up.
        let isPlayingHere = appModel.animator.isPlaying && appModel.animator.playingKeyframeID == keyframe.id
        let isHighlighted = isSelected || isPlayingHere
        let picture = appModel.storyboardImage(for: keyframe.id)
        let isYourShot = appModel.isDemoYourShot(keyframe.id)

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                PanelHeading(title: "Scene", value: "\(label.scene)")
                PanelHeading(title: "Panel", value: "\(label.panel)")
                    .foregroundStyle(isSelected ? Color.accentColor : .primary)
                if let shotType = keyframe.shotType {
                    Label(shotType.name, systemImage: shotType.symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(shotType.hint)
                }
                Spacer(minLength: 4)
                Button(role: .destructive) {
                    withAnimation(.snappy) { appModel.deleteKeyframe(keyframe.id) }
                } label: {
                    Label("Delete Panel", systemImage: "trash")
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .help("Delete this panel. Undo brings it back.")
                .accessibilityLabel("Delete scene \(label.scene), panel \(label.panel)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            PanelRule()

            Button {
                withAnimation(.snappy) { appModel.selectKeyframe(keyframe) }
            } label: {
                ZStack {
                    Rectangle().fill(.white.opacity(0.05))
                    if let picture {
                        Image(uiImage: picture.image)
                            .resizable()
                            .aspectRatio(16 / 9, contentMode: .fill)
                            .transition(.opacity)
                    } else {
                        NoPhotoPlaceholder(shotType: keyframe.shotType, compact: true)
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if isSelected {
                        Label("Showing in set", systemImage: "eye.fill")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.accentColor, in: Capsule())
                            .padding(6)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let picture {
                        Image(systemName: picture.isPhoto ? "camera.fill" : "cube.transparent")
                            .font(.caption2)
                            .padding(6)
                            .background(.black.opacity(0.45), in: Circle())
                            .padding(6)
                            .help(picture.isPhoto ? "Photo" : "Preview. Take a photo to replace it.")
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if isYourShot {
                        YourShotBadge()
                            .transition(.opacity)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isHighlighted ? Color.accentColor : .white.opacity(0.22), lineWidth: isHighlighted ? 4 : 1)
                }
                .shadow(color: isHighlighted ? Color.accentColor.opacity(0.45) : .clear, radius: 12)
                // A photo landing on this shot: a quick pop and a flash of light.
                .keyframeAnimator(initialValue: LandingPop(), trigger: landings) { content, pop in
                    content
                        // With Reduce Motion, just the flash.
                        .scaleEffect(reduceMotion ? 1 : pop.scale)
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(.white.opacity(pop.flash))
                                .allowsHitTesting(false)
                        }
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        SpringKeyframe(1.08, duration: 0.18)
                        SpringKeyframe(1, duration: 0.45, spring: .bouncy)
                    }
                    KeyframeTrack(\.flash) {
                        LinearKeyframe(0.55, duration: 0.06)
                        LinearKeyframe(0, duration: 0.5)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .animation(.smooth, value: picture?.image)
            }
            .buttonStyle(.plain)
            .hoverEffect(.lift)
            .help("Show this moment in the set")
            // Dragged by its picture, so the writing boxes below stay easy to type in.
            .draggable(keyframe.id.uuidString)
            .padding(12)

            PanelRule()
            PanelBox(title: "Dialogue", placeholder: "What's said, if anything", text: keyframe.dialogue) {
                appModel.setDialogue($0, forKeyframe: keyframe.id)
            }
            PanelRule()
            PanelBox(title: "Action / Posing", placeholder: "What happens, and how everyone is posed", text: keyframe.action) {
                appModel.setAction($0, forKeyframe: keyframe.id)
            }
            PanelRule()
            PanelBox(title: "Notes", placeholder: "Camera, timing, sound, anything else", text: keyframe.note) {
                appModel.setNote($0, forKeyframe: keyframe.id)
            }
        }
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.22), lineWidth: 1)
        }
        .animation(.snappy, value: isHighlighted)
        .onChange(of: appModel.photoLanding) { _, landing in
            if landing?.keyframeID == keyframe.id { landings += 1 }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(UUID.init(uuidString:)) else { return false }
            withAnimation(.snappy) { appModel.moveKeyframe(id, to: index) }
            return true
        }
        .contextMenu {
            if index > 0 {
                if timeline.startsScene(at: index) {
                    Button("Join Scene \(label.scene - 1)", systemImage: "arrow.uturn.up") {
                        withAnimation(.snappy) { appModel.setStartsScene(false, forKeyframe: keyframe.id) }
                    }
                } else {
                    Button("Start New Scene Here", systemImage: "rectangle.stack.badge.plus") {
                        withAnimation(.snappy) { appModel.setStartsScene(true, forKeyframe: keyframe.id) }
                    }
                }
            }
            Button("Duplicate", systemImage: "plus.square.on.square") {
                withAnimation(.snappy) { appModel.duplicateKeyframe(keyframe.id) }
            }
            Button("Move Earlier", systemImage: "arrow.left") {
                withAnimation(.snappy) { appModel.moveKeyframe(keyframe.id, to: index - 1) }
            }
            .disabled(index == 0)
            Button("Move Later", systemImage: "arrow.right") {
                withAnimation(.snappy) { appModel.moveKeyframe(keyframe.id, to: index + 1) }
            }
            .disabled(index == timeline.keyframes.count - 1)
            Divider()
            Button("Delete Panel", systemImage: "trash", role: .destructive) {
                withAnimation(.snappy) { appModel.deleteKeyframe(keyframe.id) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Scene \(label.scene), panel \(label.panel)\(keyframe.shotType.map { ", \($0.name)" } ?? "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// "SCENE 1" or "PANEL 2" across the top of a panel.
private struct PanelHeading: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(title.uppercased())
                .font(.caption2.weight(.heavy))
                .tracking(1.2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}

/// The line between a panel's sections.
private struct PanelRule: View {
    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.18))
            .frame(height: 1)
    }
}

/// One of a panel's writing boxes: its label in the corner and the text, typed in place.
/// Saves as you type, like the shot notes in the control panel.
private struct PanelBox: View {
    let title: String
    let placeholder: String
    let text: String
    let save: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased() + ":")
                .font(.caption2.weight(.heavy))
                .tracking(1.2)
                .foregroundStyle(.secondary)
            TextField(placeholder, text: Binding(get: { text }, set: save), axis: .vertical)
                .font(.callout)
                .textFieldStyle(.plain)
                .lineLimit(2...4)
                .accessibilityLabel(title)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The values a storyboard panel animates through when a photo lands on it.
private struct LandingPop {
    var scale: CGFloat = 1
    var flash: Double = 0
}

// MARK: Export

/// Export choices: an animatic, a slideshow video, a printable sheet, or a shot list.
private struct ExportItems: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        @Bindable var exports = appModel.exports

        Section {
            Button("Export Animatic", systemImage: "video.badge.waveform") {
                appModel.exportAnimatic()
            }
            .disabled(!appModel.canExportAnimatic)
            .help(appModel.canExportAnimatic
                  ? "A rough video of the scene: objects move while the camera glides between your photo angles"
                  : "Needs at least two shots and a photo of one, so the camera has an angle to start from")
            if appModel.captureLook.depthOfField != nil {
                Toggle("Depth of Field (slower)", isOn: $exports.animaticDepthOfField)
            }
        } header: {
            Text("Animatic Video")
        } footer: {
            Text("The animation as film: objects move while the camera glides between your shots' photo angles.")
        }
        Section("Slideshow Video") {
            Picker("Seconds per Shot", selection: $exports.slideshowSecondsPerShot) {
                ForEach([1.0, 1.5, 2, 3, 4, 5], id: \.self) { seconds in
                    Text(seconds.formatted(.number.precision(.fractionLength(0...1))) + " s").tag(seconds)
                }
            }
            Toggle("Crossfade", isOn: $exports.slideshowCrossfade)
            Toggle("Shot Captions", isOn: $exports.slideshowCaptions)
            Button("Export Slideshow", systemImage: "film") {
                Task { await appModel.exportSlideshow() }
            }
            .disabled(appModel.slideshowCoverage.withPhoto == 0)
        }
        Section("Storyboard Sheet (PDF)") {
            Picker("Shots per Page", selection: $exports.sheetLayout) {
                ForEach(StoryboardSheetExporter.Layout.allCases) { layout in
                    Text(layout.label).tag(layout)
                }
            }
            Toggle("Include Dialogue, Action, and Notes", isOn: $exports.sheetIncludesNotes)
            Button("Export Storyboard Sheet", systemImage: "doc.richtext") {
                appModel.exportStoryboardSheet()
            }
        }
        Section {
            Toggle("Crop to Frame Shape", isOn: $exports.cropsToFrameShape)
        } footer: {
            Text("Videos and the sheet take the camera's frame shape (\(appModel.captureLook.format.label)) instead of 16:9 with bars.")
        }
        Section {
            Button("Export Shot List", systemImage: "tablecells") {
                appModel.exportShotList()
            }
        } header: {
            Text("Shot List (CSV)")
        }
    }
}

/// After exporting: progress, a way to share the file, or what went wrong.
private struct ExportStatus: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let exports = appModel.exports

        if let progress = exports.animaticProgress {
            HStack(spacing: 12) {
                ProgressView(value: progress)
                    .frame(maxWidth: .infinity)
                Text("Rendering animatic · \(Int(progress * 100))%")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button("Cancel") { appModel.cancelAnimatic() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        } else if let error = exports.exportError {
            StatusMessage(error, kind: .error)
        } else if let file = exports.exportedFile {
            ShareLink(item: file.url) {
                Label(file.shareTitle, systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
        }
    }
}

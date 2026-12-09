//
//  WorkspacePanel.swift
//  Storyboard3DWorkspace
//

import SwiftUI

/// The control panel shown while the immersive workspace is open.
///
/// It opens on the scene itself: the selected shot, Take Photo, and the characters to pose.
/// Customize brings in the detailed editing tools (the set, adding objects, colors and sizes),
/// and Done puts them away again. Lock Scene sits in the toolbar either way. The storyboard
/// window opens beside the panel, so the shots are always in reach.
struct WorkspacePanel: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: UI.sectionSpacing) {
                SaveErrorBanner()
                if let notice = appModel.projectNotice {
                    HStack(spacing: 12) {
                        StatusMessage(notice, kind: .warning)
                        Button("Dismiss", systemImage: "xmark") { appModel.dismissProjectNotice() }
                            .labelStyle(.iconOnly)
                            .buttonBorderShape(.circle)
                            .controlSize(.small)
                            .help("Dismiss")
                    }
                }
                if appModel.isCustomizing {
                    CustomizePanel()
                        .transition(.opacity)
                } else if appModel.isTakingPhoto {
                    PhotoPanel()
                        .transition(.opacity)
                } else {
                    HomePanel()
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 24)
            .padding(.bottom, 22)
            .animation(.snappy, value: appModel.saveError)
            .animation(.smooth(duration: 0.25), value: appModel.isCustomizing)
            .animation(.smooth(duration: 0.25), value: appModel.isTakingPhoto)
            .navigationTitle(appModel.projectName)
            .toolbar {
                // Leading, where a back button goes: saves and returns to the projects screen.
                ToolbarItem(placement: .topBarLeading) {
                    ToggleImmersiveSpaceButton()
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    SceneLockButton()
                    CustomizeButton()
                }
            }
        }
        .ornament(attachmentAnchor: .scene(.bottom), contentAlignment: .top) {
            WorkspaceOrnament()
                .padding(.top, 12)
        }
        // The storyboard comes up with the workspace, beside the panel.
        .onAppear {
            if !appModel.isTimelineWindowOpen { openWindow(id: TimelineWindow.windowID) }
        }
        // The demo's opening plays once the set is in place in the room.
        .onChange(of: appModel.isBaseReady && appModel.immersiveSpaceState == .open, initial: true) { _, isReady in
            if isReady { appModel.demoSetIsReady() }
        }
        // The demo's finished storyboard is presented on its own.
        .onChange(of: appModel.finishedFilmRequest) {
            openWindow(id: StoryboardViewer.windowID)
        }
        .onDisappear {
            dismissWindow(id: TimelineWindow.windowID)
            dismissWindow(id: PoseStudioView.windowID)
        }
    }
}

/// Lock Scene, labeled, in the panel's toolbar. Its state is plain to see: a filled lock
/// tinted orange while locked.
struct SceneLockButton: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        Button {
            withAnimation(.snappy) { appModel.toggleSceneLock() }
        } label: {
            Label(appModel.isSceneLocked ? "Scene Locked" : "Lock Scene",
                  systemImage: appModel.isSceneLocked ? "lock.fill" : "lock.open")
                .contentTransition(.symbolEffect(.replace))
        }
        .labelStyle(.titleAndIcon)
        .tint(appModel.isSceneLocked ? .orange : nil)
        .symbolEffect(.bounce, value: appModel.lockNudge)
        .help(appModel.isSceneLocked
              ? "The scene is locked: nothing can be moved, posed, or deleted. Tap to unlock."
              : "Lock everything in the scene against accidental edits. Spinning, the timeline, and photos still work.")
        .accessibilityLabel(appModel.isSceneLocked ? "Unlock scene" : "Lock scene")
        .accessibilityValue(appModel.isSceneLocked ? "Locked" : "Unlocked")
    }
}

/// Customize, or Done while customizing.
private struct CustomizeButton: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        if appModel.isCustomizing {
            Button {
                withAnimation(.smooth) { appModel.isCustomizing = false }
            } label: {
                Label("Done", systemImage: "checkmark")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.borderedProminent)
            .help("Put the editing tools away")
        } else {
            Button {
                withAnimation(.smooth) {
                    if appModel.isTakingPhoto { appModel.finishTakingPhoto() }
                    appModel.isCustomizing = true
                }
            } label: {
                Label("Customize", systemImage: "slider.horizontal.3")
                    .labelStyle(.titleAndIcon)
            }
            .help("Edit the set: its surface, size and backdrop, and add or change objects")
        }
    }
}

/// Always within reach under the panel: undo and redo, the camera, and the guides menu.
/// Take Photo opens the camera; while it's open, the same spot is the shutter.
private struct WorkspaceOrnament: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var appModel = appModel

        HStack(spacing: 14) {
            HStack(spacing: 4) {
                Button("Undo", systemImage: "arrow.uturn.backward") { appModel.undo() }
                    .disabled(!appModel.canUndo)
                    .keyboardShortcut("z", modifiers: .command)
                    .help("Undo")
                Button("Redo", systemImage: "arrow.uturn.forward") { appModel.redo() }
                    .disabled(!appModel.canRedo)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .help("Redo")
            }
            .labelStyle(.iconOnly)

            if appModel.isTakingPhoto {
                ShutterButton()
            } else {
                Button {
                    withAnimation(.smooth) {
                        appModel.isCustomizing = false
                        appModel.beginTakingPhoto()
                    }
                } label: {
                    Label("Take Photo", systemImage: "camera.fill")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(appModel.animator.timeline.keyframes.isEmpty)
                .help(appModel.animator.timeline.keyframes.isEmpty
                      ? "Add a shot in the storyboard first, then photograph it here"
                      : "Frame a shot from where you stand and photograph it for the storyboard")
            }

            HStack(spacing: 4) {
                // The storyboard opens with the workspace; if it's been closed, this brings it back.
                if !appModel.isTimelineWindowOpen {
                    Button("Storyboard", systemImage: "rectangle.grid.2x2") {
                        openWindow(id: TimelineWindow.windowID)
                    }
                    .help("Open the storyboard: your shots, Play, Add Shot and export")
                }
                Menu {
                    Toggle("Labels", systemImage: "tag", isOn: $appModel.showsObjectLabels)
                    Toggle("Eyelines", systemImage: "eye", isOn: $appModel.showsEyelines)
                    Toggle("Onion Skin", systemImage: "square.on.square.dashed", isOn: $appModel.showsOnionSkin)
                    Section("Snapping") {
                        Toggle("Snap Position", systemImage: "squareshape.split.3x3", isOn: $appModel.isSnappingOn)
                        Toggle("Snap Rotation", systemImage: "angle", isOn: $appModel.isRotationSnappingOn)
                    }
                } label: {
                    Label("Show", systemImage: "eye")
                }
                .menuStyle(.button)
                .labelStyle(.iconOnly)
                .help("Guides in the room: name labels, eyelines and the 180° line, and Onion Skin (a faint ghost of the previous shot). None appear in photos. Snapping is here too.")
            }
        }
        .buttonBorderShape(.circle)
        .padding(10)
        .glassBackgroundEffect(in: Capsule())
        .animation(.snappy, value: appModel.isTakingPhoto)
        .animation(.snappy, value: appModel.isTimelineWindowOpen)
    }
}

/// A camera-style shutter: a ring around a solid disc. During the self-timer it shows
/// the count and cancels.
struct ShutterButton: View {
    @Environment(AppModel.self) private var appModel
    var size: CGFloat = 60

    var body: some View {
        Button {
            if appModel.captureCountdown != nil {
                appModel.cancelCapture()
            } else {
                appModel.startCapture()
            }
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(.white.opacity(0.9), lineWidth: 3)
                if let remaining = appModel.captureCountdown {
                    Text("\(remaining)")
                        .font(.title2.weight(.bold).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                } else if appModel.isCapturing {
                    ProgressView()
                } else {
                    Circle()
                        .fill(.white)
                        .padding(7)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .animation(.snappy, value: appModel.captureCountdown)
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .disabled(appModel.captureCountdown == nil && !appModel.canCapture)
        .accessibilityLabel(appModel.captureCountdown == nil ? "Take photo" : "Cancel photo timer")
        .help(appModel.captureCountdown == nil ? "Take the photo after a 3-second timer" : "Cancel")
    }
}

#Preview(windowStyle: .automatic) {
    WorkspacePanel()
        .environment(AppModel())
        .frame(width: UI.panelSize.width, height: UI.panelSize.height)
}

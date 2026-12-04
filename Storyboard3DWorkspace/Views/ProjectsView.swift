//
//  ProjectsView.swift
//  Storyboard3DWorkspace
//

import SwiftUI

/// Shown before the workspace opens: the prepared demo scene up top, then every project,
/// with New, Open, Rename, and Delete.
struct ProjectsView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace

    @State private var covers: [UUID: UIImage] = [:]
    @State private var renaming: ProjectStore.Info?
    @State private var newName = ""
    @State private var deleting: ProjectStore.Info?
    @State private var isChoosingStarter = false
    @State private var isOpeningDemo = false
    @State private var isConfirmingDemoReset = false

    var body: some View {
        projectList
    }

    /// Opens the demo (making it the first time), and steps into it.
    private func openDemo(fresh: Bool = false) {
        guard !isOpeningDemo else { return }
        isOpeningDemo = true
        Task {
            if await appModel.openDemo(fresh: fresh) {
                await enterWorkspace()
            }
            isOpeningDemo = false
        }
    }

    /// Everything but the demo, which has its own card.
    private var otherProjects: [ProjectStore.Info] {
        appModel.projects.filter { $0.id != appModel.demoProject?.id }
    }

    /// Creates a project from a starter and steps into it.
    private func begin(_ starter: StarterScene) {
        isChoosingStarter = false
        Task {
            if await appModel.createProject(from: starter) {
                await enterWorkspace()
            }
        }
    }

    private var projectList: some View {
        VStack(alignment: .leading, spacing: 18) {
            header

            SaveErrorBanner()

            if let error = appModel.projectError {
                StatusMessage(error, kind: .error)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    demoCard

                    if !otherProjects.isEmpty {
                        Text("Your Projects")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                            ForEach(otherProjects) { project in
                                card(for: project)
                                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                            }
                        }
                        .animation(.snappy, value: otherProjects.map(\.id))
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .padding(26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: appModel.projects) {
            covers = Dictionary(uniqueKeysWithValues: appModel.projects.compactMap { project in
                ProjectStore.coverThumbnail(for: project).map { (project.id, $0) }
            })
        }
        .alert("Rename Project", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if let renaming { appModel.renameProject(renaming.id, to: newName) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .alert("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) {
                if let deleting { appModel.deleteProject(deleting.id) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("Its scene, keyframes, and photos will be removed. This can't be undone.")
        }
        .sheet(isPresented: $isChoosingStarter) {
            NavigationStack {
                StarterPicker(action: begin)
                    .padding(26)
                    .navigationTitle("New Project")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { isChoosingStarter = false }
                        }
                    }
            }
            .frame(width: 520, height: 460)
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Storyboard 3D")
                    .font(.largeTitle.weight(.bold))
                Text("Stage scenes on your table. Frame every shot.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button {
                isChoosingStarter = true
            } label: {
                Label("New Project", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(appModel.immersiveSpaceState != .closed)
            .help("Start a new project, blank or from a ready-made set")
        }
    }

    /// The prepared scene: a set, two characters, and four shots, a tap away.
    private var demoCard: some View {
        let demo = appModel.demoProject
        return Button {
            openDemo()
        } label: {
            ZStack(alignment: .bottomLeading) {
                Group {
                    if let demo, let cover = covers[demo.id] {
                        Image(uiImage: cover)
                            .resizable()
                            .aspectRatio(16 / 9, contentMode: .fill)
                    } else {
                        // Up in the corner, clear of the title and description below.
                        LaunchLogoArtwork()
                            .frame(width: 110, height: 110)
                            .padding(20)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(LinearGradient(colors: [Color(red: 0.16, green: 0.27, blue: 0.45),
                                                                Color(red: 0.10, green: 0.14, blue: 0.24)],
                                                       startPoint: .top, endPoint: .bottom))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 300)
                .clipped()

                LinearGradient(colors: [.clear, .black.opacity(0.2), .black.opacity(0.78)],
                               startPoint: .center, endPoint: .bottom)

                HStack(alignment: .bottom, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(StarterScene.walkHome.name)
                            .font(.title.weight(.bold))
                        Text("A ready-made scene: two characters and four shots. Spin the set, pose the characters, play the shots, and take a photo.")
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.8))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    Group {
                        if isOpeningDemo {
                            ProgressView()
                        } else {
                            Label(demo == nil ? "Open Scene" : "Continue", systemImage: "arrow.right")
                                .font(.headline)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Color.accentColor, in: Capsule())
                }
                .foregroundStyle(.white)
                .padding(20)
            }
            .clipShape(RoundedRectangle(cornerRadius: UI.corner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: UI.corner, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 1)
            }
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: UI.corner, style: .continuous))
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .disabled(appModel.immersiveSpaceState != .closed || isOpeningDemo)
        .accessibilityLabel("Open \(StarterScene.walkHome.name), the ready-made scene")
        .overlay(alignment: .topTrailing) {
            if demo != nil {
                Menu {
                    Button("Start Over", systemImage: "arrow.counterclockwise") { isConfirmingDemoReset = true }
                } label: {
                    Label("More", systemImage: "ellipsis")
                        .labelStyle(.iconOnly)
                }
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .padding(10)
                .accessibilityLabel("Options for \(StarterScene.walkHome.name)")
            }
        }
        .alert("Start the scene over?", isPresented: $isConfirmingDemoReset) {
            Button("Start Over", role: .destructive) { openDemo(fresh: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its poses, shots, and photos go back to how they first were.")
        }
    }

    /// A large cover card: the project's best photo, its name over a soft shadow, and
    /// how many shots it has.
    private func card(for project: ProjectStore.Info) -> some View {
        Button {
            Task {
                if await appModel.openProject(project) {
                    await enterWorkspace()
                }
            }
        } label: {
            ZStack(alignment: .bottomLeading) {
                cover(for: project)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(16 / 9, contentMode: .fit)

                LinearGradient(colors: [.clear, .black.opacity(0.15), .black.opacity(0.72)],
                               startPoint: .center, endPoint: .bottom)

                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text(subtitle(for: project))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .foregroundStyle(.white)
                .padding(14)
            }
            .clipShape(RoundedRectangle(cornerRadius: UI.corner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: UI.corner, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 1)
            }
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: UI.corner, style: .continuous))
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .disabled(appModel.immersiveSpaceState != .closed)
        .overlay(alignment: .topTrailing) {
            Menu {
                Button("Rename", systemImage: "pencil") {
                    newName = project.name
                    renaming = project
                }
                Button("Duplicate", systemImage: "plus.square.on.square") {
                    appModel.duplicateProject(project.id)
                }
                Button("Delete", systemImage: "trash", role: .destructive) {
                    deleting = project
                }
            } label: {
                Label("More", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
            }
            .buttonBorderShape(.circle)
            .controlSize(.small)
            .padding(8)
            .accessibilityLabel("Options for \(project.name)")
        }
    }

    @ViewBuilder
    private func cover(for project: ProjectStore.Info) -> some View {
        if let cover = covers[project.id] {
            Image(uiImage: cover)
                .resizable()
                .aspectRatio(16 / 9, contentMode: .fill)
        } else {
            // No photos yet: a calm gradient tinted per project, with a diorama glyph.
            let hue = Double(project.id.uuid.0) / 255
            ZStack {
                LinearGradient(colors: [Color(hue: hue, saturation: 0.35, brightness: 0.42),
                                        Color(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1),
                                              saturation: 0.45, brightness: 0.22)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "cube.transparent")
                    .font(.system(size: 44, weight: .ultraLight))
                    .foregroundStyle(.white.opacity(0.35))
                    .offset(y: -14)
            }
        }
    }

    private func subtitle(for project: ProjectStore.Info) -> String {
        let edited = "Edited \(project.modified.formatted(.relative(presentation: .named)))"
        guard let shots = project.shotCount, shots > 0 else { return edited }
        return "\(shots) shot\(shots == 1 ? "" : "s") · \(edited)"
    }

    /// Opens the immersive workspace for the project that was just loaded.
    private func enterWorkspace() async {
        guard appModel.currentProject != nil, appModel.immersiveSpaceState == .closed else { return }
        appModel.immersiveSpaceState = .inTransition
        switch await openImmersiveSpace(id: appModel.immersiveSpaceID) {
        case .opened:
            // `.open` is set by ImmersiveView.onAppear.
            break
        case .userCancelled, .error:
            appModel.immersiveSpaceState = .closed
        @unknown default:
            appModel.immersiveSpaceState = .closed
        }
    }
}

#Preview(windowStyle: .automatic) {
    ProjectsView()
        .environment(AppModel())
        .frame(width: UI.panelSize.width, height: UI.panelSize.height)
}

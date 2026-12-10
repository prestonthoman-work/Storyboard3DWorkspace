//
//  ContentView.swift
//  Storyboard3DWorkspace
//
//  Created by Preston Thoman on 11/4/26.
//

import SwiftUI

struct ContentView: View {

    @Environment(AppModel.self) private var appModel
    /// The launch logo is on screen. It plays once per launch, over the projects panel.
    @State private var showsLaunchLogo = false

    /// Composing a shot in the workspace: the panel widens so the preview sits beside its controls.
    private var isComposing: Bool {
        appModel.immersiveSpaceState == .open && appModel.isComposingShot && !appModel.isCustomizing
    }

    private var panelSize: CGSize { isComposing ? UI.composePanelSize : UI.panelSize }

    var body: some View {
        Group {
            if appModel.immersiveSpaceState == .open {
                WorkspacePanel()
            } else {
                ProjectsView()
            }
        }
        .frame(width: panelSize.width, height: panelSize.height)
        .animation(.smooth(duration: 0.3), value: isComposing)
        .overlay {
            if showsLaunchLogo {
                LaunchLogoOverlay { showsLaunchLogo = false }
            }
        }
        .onAppear {
            guard !appModel.hasPlayedLaunchLogo, appModel.immersiveSpaceState == .closed else { return }
            appModel.hasPlayedLaunchLogo = true
            showsLaunchLogo = true
        }
        .task {
            await appModel.loadDefaultBackgroundIfNeeded()
        }
        // DEBUG-only screenshot staging; does nothing unless launched with -PCEnabled 1.
        .presentationCapture()
    }
}

#Preview(windowStyle: .automatic) {
    ContentView()
        .environment(AppModel())
}

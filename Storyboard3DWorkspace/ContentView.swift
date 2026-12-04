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

    var body: some View {
        Group {
            if appModel.immersiveSpaceState == .open {
                WorkspacePanel()
            } else {
                ProjectsView()
            }
        }
        .frame(width: UI.panelSize.width, height: UI.panelSize.height)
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

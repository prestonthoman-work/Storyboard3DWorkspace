//
//  LaunchLogo.swift
//  Storyboard3DWorkspace
//

import SwiftUI

/// The app's mark, built from the icon's own layers: the sky, the round base, and the house and
/// tree on it. `depth` spreads the layers apart in space (0 lays them flat).
struct LaunchLogoArtwork: View {
    var depth: CGFloat = 0
    var setDrop: CGFloat = 0

    var body: some View {
        ZStack {
            Image("LogoSky")
                .resizable()
                .scaledToFit()
                .clipShape(Circle())
            Image("LogoBase")
                .resizable()
                .scaledToFit()
                .offset(z: depth)
            Image("LogoSet")
                .resizable()
                .scaledToFit()
                .offset(y: -setDrop)
                .offset(z: depth * 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Plays once when the app opens: the mark assembles in front of the projects panel, its layers
/// settling into depth, then it drifts toward the viewer and fades away. It never takes taps,
/// and the panel behind it is usable the whole time. With Reduce Motion on, it simply fades
/// in and out in place.
struct LaunchLogoOverlay: View {
    let finished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opacity: Double = 0
    @State private var scale: CGFloat = 0.86
    @State private var depth: CGFloat = 0
    @State private var setDrop: CGFloat = 26
    @State private var forward: CGFloat = 30
    @State private var titleOpacity: Double = 0

    var body: some View {
        VStack(spacing: 18) {
            LaunchLogoArtwork(depth: depth, setDrop: setDrop)
                .frame(width: 230, height: 230)
                .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
            Text("Storyboard 3D")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .opacity(titleOpacity)
        }
        .scaleEffect(scale)
        .opacity(opacity)
        .offset(z: forward)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task { await play() }
    }

    private func play() async {
        if reduceMotion {
            scale = 1
            depth = 18
            setDrop = 0
            forward = 40
            titleOpacity = 1
            withAnimation(.easeOut(duration: 0.25)) { opacity = 1 }
            try? await Task.sleep(for: .seconds(1.0))
            withAnimation(.easeIn(duration: 0.3)) { opacity = 0 }
            try? await Task.sleep(for: .seconds(0.35))
            finished()
            return
        }
        // Assemble: fade in, grow, and pull the layers apart into a little diorama.
        withAnimation(.spring(response: 0.6, dampingFraction: 0.78)) {
            opacity = 1
            scale = 1
            depth = 22
            setDrop = 0
            forward = 60
        }
        try? await Task.sleep(for: .seconds(0.35))
        withAnimation(.easeOut(duration: 0.4)) { titleOpacity = 1 }
        try? await Task.sleep(for: .seconds(1.0))
        // Away: drift toward the viewer and fade.
        withAnimation(.easeIn(duration: 0.45)) {
            opacity = 0
            scale = 1.06
            forward = 110
        }
        try? await Task.sleep(for: .seconds(0.5))
        finished()
    }
}

//
//  StoryboardViewer.swift
//  Storyboard3DWorkspace
//

import SwiftUI

/// A cinema-style screening of the storyboard in its own large window: each shot's
/// primary photo with a slow push-in, crossfades between shots, and the shot number and
/// notes as a caption. Controls fade away while it plays. It opens on a title card and
/// ends on a card to watch again or share, like the end of a film.
struct StoryboardViewer: View {
    static let windowID = "storyboard-viewer"

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum Phase { case title, shots, end }
    @State private var phase = Phase.title
    @State private var index = 0
    @State private var isPlaying = true
    @State private var showsControls = true
    /// Drives the push-in: 0 at the start of a shot, 1 at its end.
    @State private var zoom: CGFloat = 0
    @State private var hideControlsTask: Task<Void, Never>?

    private struct Shot: Identifiable {
        let id: Keyframe.ID
        /// The storyboard label, like 1A, matching the storyboard window.
        let label: String
        let image: UIImage
        let note: String
        let shotType: ShotType?
    }

    private var shots: [Shot] {
        let timeline = appModel.animator.timeline
        let labels = timeline.labels
        return timeline.keyframes.compactMap { keyframe in
            guard let photo = appModel.photos.primaryPhoto(for: keyframe.id),
                  let image = appModel.photos.image(for: photo) else { return nil }
            return Shot(id: keyframe.id, label: labels[keyframe.id]?.code ?? "", image: image,
                        note: keyframe.note, shotType: keyframe.shotType)
        }
    }

    /// Longer than the slideshow export default, so there's time to read the notes.
    private var secondsPerShot: Double { max(appModel.exports.slideshowSecondsPerShot, 2) + 1.5 }

    var body: some View {
        let shots = shots

        ZStack {
            Color.black

            if shots.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "film")
                        .font(.system(size: 44, weight: .light))
                    Text("Take a photo for a shot to screen your storyboard.")
                        .foregroundStyle(.secondary)
                }
            } else if phase == .title {
                titleCard
                    .transition(.opacity)
            } else if phase == .end {
                endCard
                    .transition(.opacity)
            } else {
                let shot = shots[min(index, shots.count - 1)]

                Image(uiImage: shot.image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    // The slow push-in is skipped with Reduce Motion.
                    .scaleEffect(reduceMotion ? 1 : 1 + zoom * 0.06)
                    .id(shot.id)
                    .transition(.opacity)

                caption(for: shot, total: shots.count)
                    .id("caption-\(shot.id)")
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))

                controls(count: shots.count)
                    .opacity(showsControls ? 1 : 0)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 32))
        .contentShape(Rectangle())
        .onTapGesture { revealControls() }
        .onAppear { watchFromStart() }
        // The title card holds for a moment, then the first shot comes up.
        .task(id: phase) {
            guard phase == .title else { return }
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled, phase == .title else { return }
            withAnimation(.easeInOut(duration: 0.9)) { phase = .shots }
            startShot()
            revealControls()
        }
        .task(id: "\(index)-\(isPlaying)-\(shots.count)-\(phase)") {
            guard phase == .shots, isPlaying, !shots.isEmpty else { return }
            try? await Task.sleep(for: .seconds(secondsPerShot))
            guard !Task.isCancelled else { return }
            // Played through: the end card, instead of starting over.
            if index >= shots.count - 1 {
                withAnimation(.easeInOut(duration: 0.9)) { phase = .end }
            } else {
                advance(by: 1, count: shots.count)
            }
        }
    }

    /// The first scene's heading, if it has one.
    private var sceneTitle: String? {
        let title = appModel.animator.timeline.keyframes.first?.sceneTitle ?? ""
        return title.isEmpty ? nil : title
    }

    private var titleCard: some View {
        VStack(spacing: 14) {
            Text(appModel.projectName)
                .font(.system(size: 64, weight: .bold, design: .serif))
                .multilineTextAlignment(.center)
            if let sceneTitle {
                Text(sceneTitle.uppercased())
                    .font(.title3.weight(.semibold))
                    .tracking(6)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white)
        .padding(48)
    }

    private var endCard: some View {
        VStack(spacing: 28) {
            VStack(spacing: 8) {
                Text(appModel.projectName)
                    .font(.system(size: 48, weight: .bold, design: .serif))
                Text(shots.count == 1 ? "1 shot, storyboarded in 3D" : "\(shots.count) shots, storyboarded in 3D")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)

            HStack(spacing: 16) {
                Button("Watch Again", systemImage: "arrow.counterclockwise") { watchFromStart() }
                ShareVideoButton()
                Button("Done", systemImage: "checkmark") { dismissWindow(id: Self.windowID) }
            }
            .controlSize(.large)
        }
        .padding(48)
    }

    private func watchFromStart() {
        index = 0
        isPlaying = true
        zoom = 0
        withAnimation(.easeInOut(duration: 0.6)) { phase = .title }
    }

    private func caption(for shot: Shot, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SHOT \(shot.label)" + (shot.shotType.map { "  ·  \($0.name.uppercased())" } ?? ""))
                .font(.caption.weight(.semibold).monospacedDigit())
                .tracking(3)
                .foregroundStyle(.white.opacity(0.7))
            if !shot.note.isEmpty {
                Text(shot.note)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .lineLimit(3)
            }
        }
        .shadow(color: .black.opacity(0.8), radius: 8)
        .frame(maxWidth: 720, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .padding(.horizontal, 48)
        .padding(.bottom, 92)
    }

    private func controls(count: Int) -> some View {
        VStack {
            // Story-style progress: one segment per shot.
            HStack(spacing: 6) {
                ForEach(0..<count, id: \.self) { segment in
                    GeometryReader { geometry in
                        Capsule().fill(.white.opacity(0.25))
                            .overlay(alignment: .leading) {
                                Capsule().fill(.white)
                                    .frame(width: geometry.size.width * fill(for: segment))
                            }
                    }
                    .frame(height: 4)
                }
            }
            .padding(.horizontal, 48)
            .padding(.top, 28)

            Spacer()

            HStack(spacing: 18) {
                Button("Previous", systemImage: "backward.fill") { advance(by: -1, count: count) }
                Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                    isPlaying.toggle()
                    if isPlaying { startShot() }
                    revealControls()
                }
                .font(.title2)
                Button("Next", systemImage: "forward.fill") { advance(by: 1, count: count) }
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.circle)
            .padding(10)
            .glassBackgroundEffect(in: Capsule())
            .padding(.bottom, 24)
        }
        .animation(.easeInOut(duration: 0.4), value: showsControls)
    }

    private func fill(for segment: Int) -> CGFloat {
        if segment < index { return 1 }
        if segment > index { return 0 }
        return isPlaying ? zoom : 1
    }

    private func advance(by step: Int, count: Int) {
        guard count > 0 else { return }
        // Next on the last shot goes to the end card, as playing through does;
        // Previous stops at the first shot.
        if index + step >= count {
            withAnimation(.easeInOut(duration: 0.9)) { phase = .end }
            return
        }
        withAnimation(.easeInOut(duration: 0.9)) {
            index = max(index + step, 0)
        }
        startShot()
    }

    /// Restarts the push-in for the current shot.
    private func startShot() {
        zoom = 0
        guard isPlaying else { return }
        withAnimation(.linear(duration: secondsPerShot)) { zoom = 1 }
    }

    private func revealControls() {
        showsControls = true
        hideControlsTask?.cancel()
        hideControlsTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, isPlaying else { return }
            showsControls = false
        }
    }
}

/// Share the storyboard as a video: makes the slideshow first if there isn't one yet.
private struct ShareVideoButton: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let exports = appModel.exports
        // Only a video export is shared from here: the last export could be a PDF sheet or a CSV.
        if let file = exports.exportedFile, file.url.pathExtension.lowercased() == "mp4" {
            ShareLink(item: file.url) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent)
        } else if exports.isExporting {
            ProgressView("Making video…")
        } else {
            Button {
                Task { await appModel.exportSlideshow() }
            } label: {
                Label("Make Video", systemImage: "film")
            }
            .buttonStyle(.borderedProminent)
            .disabled(appModel.slideshowCoverage.withPhoto == 0)
        }
    }
}

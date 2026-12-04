//
//  DemoGuideViews.swift
//  Storyboard3DWorkspace
//
//  The demo's guided moments in the panel, the set, and the storyboard, plus quick poses,
//  which every project has.
//

import SwiftUI

/// The demo's one task, at the top of the panel: watch, pose the character to match the
/// outline, then take the photo. Hidden in other projects and once the demo is finished.
struct DemoTaskCard: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        if let stage = appModel.demoStage, stage != .finished, let yours = appModel.demoYourShot,
           let character = appModel.objects.first(where: { $0.id == yours.characterID }) {
            let shot = appModel.shotCode(yours.keyframe.id)
            VStack(alignment: .leading, spacing: 12) {
                Label("Your Shot · \(shot)", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)

                switch stage {
                case .intro:
                    Text(appModel.animator.isPlaying ? "Watch the scene play out…" : "Place the set to watch the scene play out.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                case .pose:
                    if appModel.isPosingDemoShot {
                        Text("Pose \(character.name) to match the glowing outline.")
                            .font(.title3.weight(.semibold))
                        PoseMatchMeter(match: appModel.demoPoseMatch ?? 0)
                        QuickPoseRow(characterID: character.id)
                        Text("Try a quick pose, or open Pose and move \(character.name)'s joints by hand.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        goToShot(yours.keyframe, label: "Go to Your Shot")
                    }
                case .photo:
                    Text("\(character.name) is in place. Take the photo for shot \(shot).")
                        .font(.title3.weight(.semibold))
                    Button {
                        withAnimation(.smooth) {
                            if appModel.animator.selectedKeyframeID != yours.keyframe.id { appModel.selectKeyframe(yours.keyframe) }
                            appModel.isCustomizing = false
                            appModel.beginTakingPhoto()
                        }
                    } label: {
                        Label("Take Photo", systemImage: "camera.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(appModel.isTakingPhoto)
                case .finished:
                    EmptyView()
                }
            }
            .padding(UI.sectionPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .platter()
            .overlay {
                RoundedRectangle(cornerRadius: UI.smallCorner * 2, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 2)
            }
            .animation(.snappy, value: stage)
        }
    }

    private func goToShot(_ keyframe: Keyframe, label: String) -> some View {
        Button {
            withAnimation(.snappy) { appModel.selectKeyframe(keyframe) }
        } label: {
            Label(label, systemImage: "arrow.right.circle.fill")
        }
        .buttonStyle(.borderedProminent)
    }
}

/// How close the pose is to the target, as a bar and a percentage.
struct PoseMatchMeter: View {
    let match: Double

    var body: some View {
        let isClose = match >= AppModel.poseMatchThreshold - 0.1
        HStack(spacing: 12) {
            ProgressView(value: match)
                .tint(isClose ? .green : .accentColor)
            Text(match.formatted(.percent.precision(.fractionLength(0))))
                .font(.title3.weight(.bold).monospacedDigit())
                .contentTransition(.numericText(value: match))
                .frame(minWidth: 60, alignment: .trailing)
        }
        .animation(.snappy, value: match)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pose match")
        .accessibilityValue(match.formatted(.percent.precision(.fractionLength(0))))
    }
}

/// Over the target outline in the set: the match, large enough to read from where you stand.
struct PoseMatchReadout: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        if let match = appModel.demoPoseMatch, appModel.demoPoseTarget != nil {
            VStack(spacing: 2) {
                Text("Match the outline")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(match.formatted(.percent.precision(.fractionLength(0))))
                    .font(.title.weight(.bold).monospacedDigit())
                    .contentTransition(.numericText(value: match))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassBackgroundEffect(in: Capsule())
            .animation(.snappy, value: match)
        }
    }
}

/// One-tap storytelling poses for a character. Pose Studio is still there for the details.
struct QuickPoseRow: View {
    @Environment(AppModel.self) private var appModel
    let characterID: ObjectID

    static let presets: [PosePreset] = [.standing, .waving, .walking, .pointing, .crouching]

    var body: some View {
        let isProtected = appModel.isProtected(characterID)
        let current = appModel.workspace.object(withID: characterID).flatMap { object -> CharacterPose? in
            _ = appModel.poseEditor.revision
            return appModel.poseEditor.pose(of: object)
        }

        HStack(spacing: 6) {
            ForEach(Self.presets) { preset in
                let isCurrent = current?.matches(preset.pose) ?? false
                Button {
                    if appModel.selectedObjectID != characterID { appModel.selectObject(characterID) }
                    appModel.applyPreset(preset)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: preset.symbol)
                            .font(.title3)
                            .frame(height: 24)
                        Text(Self.shortName(preset))
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tint(isCurrent ? .accentColor : nil)
                .help(preset.name)
                .accessibilityLabel(preset.name)
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
        .disabled(isProtected)
    }

    static func shortName(_ preset: PosePreset) -> String {
        switch preset {
        case .standing: "Stand"
        case .waving: "Wave"
        case .walking: "Walk"
        case .pointing: "Point"
        case .crouching: "Crouch"
        default: preset.name
        }
    }
}

/// The storyboard's picture for the viewer's shot until it has a photo.
struct YourShotPlaceholder: View {
    var body: some View {
        ZStack {
            Rectangle().fill(Color.accentColor.opacity(0.08))
            VStack(spacing: 6) {
                Image(systemName: "camera.viewfinder")
                    .font(.title)
                Text("Your shot")
                    .font(.callout.weight(.bold))
            }
            .foregroundStyle(Color.accentColor)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .padding(3)
        }
    }
}

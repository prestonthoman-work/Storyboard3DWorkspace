//
//  DemoGuideViews.swift
//  Storyboard3DWorkspace
//
//  The demo's activity card and the storyboard's "Your shot" badge, plus quick poses,
//  which every project has.
//

import SwiftUI

/// The demo's activity, at the top of the panel: watch the scene, then three short steps to
/// make a shot of your own. Each step is one button; finished steps get a check, and only
/// the current step shows its button, so there's always exactly one thing to do next.
/// Hidden in other projects and once the demo is finished.
struct DemoTaskCard: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        if let stage = appModel.demoStage, stage != .finished, let activity = appModel.demoActivity,
           stage == .intro || appModel.demoStep != nil {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Label {
                        Text("Make Your Own Shot")
                    } icon: {
                        Image(systemName: "sparkles")
                            .foregroundStyle(Color.accentColor)
                    }
                    .font(.title3.weight(.bold))
                    Text(stage == .intro
                         ? (appModel.animator.isPlaying ? "Watch the scene first. Your turn comes right after."
                                                        : "The scene plays as soon as the set is in place.")
                         : "Three quick steps, and your shot joins the storyboard.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(AppModel.DemoStep.allCases, id: \.self) { step in
                        row(step, activity: activity, current: appModel.demoStep)
                    }
                }
                .opacity(stage == .intro ? 0.5 : 1)
            }
            .padding(UI.sectionPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .platter()
            .overlay {
                RoundedRectangle(cornerRadius: UI.smallCorner * 2, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 2)
            }
            .animation(.snappy, value: appModel.demoStep)
            .animation(.snappy, value: stage)
        }
    }

    private func title(_ step: AppModel.DemoStep, activity: StarterScene.DemoActivity) -> String {
        switch step {
        case .addShot: "Add a new shot"
        case .pose: activity.instruction
        case .photo: "Take a photo of it"
        }
    }

    @ViewBuilder
    private func row(_ step: AppModel.DemoStep, activity: StarterScene.DemoActivity, current: AppModel.DemoStep?) -> some View {
        let isDone = current.map { step.rawValue < $0.rawValue } ?? false
        let isCurrent = step == current

        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(isDone ? Color.green : isCurrent ? Color.accentColor : Color.white.opacity(0.12))
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.callout.weight(.bold))
                } else {
                    Text("\(step.rawValue + 1)")
                        .font(.callout.weight(.bold).monospacedDigit())
                }
            }
            .frame(width: 30, height: 30)
            .foregroundStyle(.white)

            VStack(alignment: .leading, spacing: 8) {
                Text(title(step, activity: activity))
                    .font(isCurrent ? .title3.weight(.semibold) : .body)
                    .foregroundStyle(isCurrent ? .primary : isDone ? .secondary : .tertiary)
                    .padding(.top, isCurrent ? 1 : 4)
                if isCurrent {
                    Text(hint(step, activity: activity))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    action(step, activity: activity)
                        .controlSize(.large)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Step \(step.rawValue + 1) of 3: \(title(step, activity: activity))\(isDone ? ", done" : "")")
    }

    private func hint(_ step: AppModel.DemoStep, activity: StarterScene.DemoActivity) -> String {
        switch step {
        case .addShot:
            "It's added after the last panel, starting from that moment."
        case .pose:
            "One tap, then look at \(activity.character) in the set."
        case .photo:
            appModel.isTakingPhoto
                ? "Look at the set through the frame, then press the shutter."
                : "The camera opens in the set. Frame the moment, then press the shutter."
        }
    }

    @ViewBuilder
    private func action(_ step: AppModel.DemoStep, activity: StarterScene.DemoActivity) -> some View {
        switch step {
        case .addShot:
            Button {
                withAnimation(.snappy) { appModel.demoAddShot() }
            } label: {
                Label("Add Shot", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(.accentColor)
        case .pose:
            Button {
                withAnimation(.snappy) { appModel.demoPoseCharacter() }
            } label: {
                Label(QuickPoseRow.shortName(activity.pose), systemImage: activity.pose.symbol)
            }
            .buttonStyle(.borderedProminent)
            .tint(.accentColor)
        case .photo:
            Button {
                withAnimation(.smooth) { appModel.demoTakePhoto() }
            } label: {
                Label("Take Photo", systemImage: "camera.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(.accentColor)
            .disabled(appModel.isTakingPhoto)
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

/// Marks the viewer's own shot in the storyboard during the demo.
struct YourShotBadge: View {
    var body: some View {
        Label("Your shot", systemImage: "sparkles")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.accentColor, in: Capsule())
            .padding(6)
    }
}

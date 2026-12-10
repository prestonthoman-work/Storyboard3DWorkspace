//
//  DemoGuideViews.swift
//  Storyboard3DWorkspace
//
//  The demo's activity card and the storyboard's "Your shot" badge, plus quick poses,
//  which every project has.
//

import SwiftUI

/// The demo's activity, at the top of the panel: watch the scene, then three tasks to make a
/// panel of your own. Each task has a checkbox that's checked the moment it's done, and the
/// current one spells out where to tap, so there's always one clear thing to do next. A
/// "Do It for Me" button does the current step for anyone who'd rather just watch.
/// Once the photo is in, every step shows its check. Hidden in other projects.
struct DemoTaskCard: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let stage = appModel.demoStage, let activity = appModel.demoActivity,
           stage != .activity || appModel.demoStep != nil {
            let panel = appModel.demoNewPanelNumber
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Label {
                        Text(stage == .finished ? "Your Shot Is In!" : "Make Your Own Shot")
                    } icon: {
                        Image(systemName: stage == .finished ? "checkmark.seal.fill" : "sparkles")
                            .foregroundStyle(stage == .finished ? Color.green : Color.accentColor)
                    }
                    .font(.title3.weight(.bold))
                    Text(subtitle(stage, panel: panel))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(AppModel.DemoStep.allCases, id: \.self) { step in
                        row(step, activity: activity, panel: panel, stage: stage)
                    }
                }
                .opacity(stage == .intro ? 0.5 : 1)

                if stage == .finished {
                    whatsNext(activity: activity)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(UI.sectionPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .platter()
            .overlay {
                RoundedRectangle(cornerRadius: UI.smallCorner * 2, style: .continuous)
                    .strokeBorder((stage == .finished ? Color.green : Color.accentColor).opacity(0.5), lineWidth: 2)
            }
            .animation(.snappy, value: appModel.demoStep)
            .animation(.snappy, value: appModel.isDemoCharacterSelected)
            .animation(.snappy, value: appModel.isComposingShot)
            .animation(.snappy, value: stage)
        }
    }

    /// Once every box is checked: two places to go next, each a button that takes you there.
    private func whatsNext(activity: StarterScene.DemoActivity) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text("What's next? Try one:")
                .font(.headline)
            HStack(alignment: .top, spacing: 10) {
                nextStep(title: "Customize", systemImage: "slider.horizontal.3",
                         detail: "Change the set's surface and size, or add objects. It's also the sliders button at the top right of this panel.") {
                    withAnimation(.smooth) {
                        if appModel.isComposingShot { appModel.finishComposingShot() }
                        appModel.customizeSection = .set
                        appModel.isCustomizing = true
                    }
                }
                nextStep(title: "Pose", systemImage: "figure.walk.motion",
                         detail: "Pose \(activity.character) by hand in the Pose Studio. It's also under each character below: tap a name, then Pose.") {
                    if let id = appModel.demoCharacterID { appModel.selectObject(id) }
                    openWindow(id: PoseStudioView.windowID)
                }
            }
        }
    }

    private func nextStep(title: String, systemImage: String, detail: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: action) {
                Label(title, systemImage: systemImage)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.accentColor)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func subtitle(_ stage: AppModel.DemoStage, panel: Int) -> String {
        switch stage {
        case .intro:
            appModel.animator.isPlaying ? "Watch the scene first. Your turn comes right after."
                                        : "The scene plays as soon as the set is in place."
        case .activity:
            "Add a shot of your own, pose it, and photograph it. Each box gets a check when it's done."
        case .finished:
            "Panel \(panel) is in the storyboard with your photo. Press Play in the storyboard to watch the whole scene."
        }
    }

    private func title(_ step: AppModel.DemoStep, activity: StarterScene.DemoActivity, panel: Int) -> String {
        switch step {
        case .addShot: "Add a new shot"
        case .pose: "\(activity.instruction.trimmingCharacters(in: CharacterSet(charactersIn: "."))) in Panel \(panel)"
        case .photo: "Take a photo of Panel \(panel)"
        }
    }

    /// How to do a step: what to tap, in order. Plain numbered lines, so the only boxes
    /// on the card are the three tasks, each checked once it's done.
    private func howTo(_ step: AppModel.DemoStep, activity: StarterScene.DemoActivity, panel: Int) -> [String] {
        switch step {
        case .addShot:
            ["In the Storyboard window, tap + Add Shot at the top right.",
             "It appears as Panel \(panel), right after Panel \(panel - 1)."]
        case .pose:
            appModel.isDemoCharacterSelected
                ? ["\(activity.character) is selected.",
                   "In the row of poses under \(activity.character)'s name below, tap \(QuickPoseRow.shortName(activity.pose))."]
                : ["Under Characters below, tap \(activity.character) (\(activity.lookFor) in the set).",
                   "In the row of poses that opens under her name, tap \(QuickPoseRow.shortName(activity.pose))."]
        case .photo:
            ["Tap Compose Shot at the bottom of this panel.",
             "A small camera appears in the set, with a live preview in the panel. Pinch and drag the camera (or tap Use My View) until \(activity.character) is in the preview, then press Take Photo."]
        }
    }

    @ViewBuilder
    private func row(_ step: AppModel.DemoStep, activity: StarterScene.DemoActivity, panel: Int, stage: AppModel.DemoStage) -> some View {
        let current = appModel.demoStep
        let isDone = stage == .finished || (current.map { step.rawValue < $0.rawValue } ?? false)
        let isCurrent = stage == .activity && step == current
        let stepTitle = title(step, activity: activity, panel: panel)

        HStack(alignment: .top, spacing: 12) {
            // A checkbox for the task: empty until it's done, then a green check.
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isDone ? Color.green : Color.clear)
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isDone ? Color.green : isCurrent ? Color.accentColor : Color.white.opacity(0.35),
                                  lineWidth: 2.5)
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.heavy))
                        .foregroundStyle(.white)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 8) {
                Text(stepTitle)
                    .font(isCurrent ? .title3.weight(.semibold) : .body)
                    .foregroundStyle(isCurrent ? .primary : isDone ? .secondary : .tertiary)
                    .padding(.top, isCurrent ? 1 : 4)
                if isCurrent {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(howTo(step, activity: activity, panel: panel).enumerated()), id: \.offset) { index, line in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(index + 1).")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                Text(line)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .font(.callout)
                        }
                    }
                    action(step, activity: activity)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Step \(step.rawValue + 1) of 3: \(stepTitle)\(isDone ? ", done" : "")")
    }

    /// Does the current step for the viewer. The steps above say how to do it by hand.
    @ViewBuilder
    private func action(_ step: AppModel.DemoStep, activity: StarterScene.DemoActivity) -> some View {
        Button {
            withAnimation(.snappy) {
                switch step {
                case .addShot: appModel.demoAddShot()
                case .pose: appModel.demoPoseCharacter()
                case .photo: appModel.demoTakePhoto()
                }
            }
        } label: {
            Label("Do It for Me", systemImage: "wand.and.stars")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(step == .photo && appModel.isComposingShot)
        .help(step == .photo ? "Bring out the shot camera on your panel" : "Do this step for me")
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

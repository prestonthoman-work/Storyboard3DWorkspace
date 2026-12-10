//
//  SetPanel.swift
//  Storyboard3DWorkspace
//

import SwiftUI

/// What the base is made of and how big it is. (The base finds a table by itself. Each shot's
/// photographic background is chosen in Compose Shot.)
struct SetPanel: View {
    var body: some View {
        VStack(alignment: .leading, spacing: UI.sectionSpacing) {
            PanelScroll {
                SurfaceSection()
                LockableSection { SizeSection() }
            }

            HintRow(hints: [
                ("arrow.trianglehead.2.clockwise.rotate.90", "Pinch the brass rim and drag to spin the whole set"),
                ("hand.draw", "Slide the set by the brass handle on its front edge"),
            ])
        }
    }
}

/// The set's surface and size are part of the scene, so Lock Scene holds them too.
private struct LockableSection<Content: View>: View {
    @Environment(AppModel.self) private var appModel
    @ViewBuilder var content: Content

    var body: some View {
        content
            .disabled(appModel.isSceneLocked)
            .opacity(appModel.isSceneLocked ? 0.5 : 1)
    }
}

// MARK: - Surface

private struct SurfaceSection: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        PanelSection("Surface", symbol: "square.3.layers.3d") {
            LockableSection { surfaceControls }
            // Outside the lock, like the Objects tab: the key isn't part of the scene.
            ClaudeKeyButton(generates: "Bases")
        }
    }

    @ViewBuilder private var surfaceControls: some View {
        @Bindable var appModel = appModel

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ForEach(BaseTemplate.allCases) { template in
                    TemplateTile(template: template,
                                 isSelected: appModel.base.origin == .template(template)) {
                        appModel.applyBaseTemplate(template)
                        // Choosing a surface is a sign the base is where they want it.
                        appModel.confirmBase()
                    }
                }
            }

            if case .generated = appModel.base.origin {
                Label("Now: \(appModel.base.name)", systemImage: "sparkles")
                    .font(.callout.weight(.semibold))
            }

            PromptField(placeholder: appModel.isSampleMode ? "Or describe one, like desert dunes"
                                                           : "Or describe one, like a snowy forest clearing",
                        text: $appModel.basePrompt,
                        isWorking: appModel.isGeneratingBase,
                        canSubmit: appModel.canGenerateBase) {
                generate()
            }

            if let error = appModel.baseError {
                HStack(alignment: .top, spacing: 10) {
                    StatusMessage(error, kind: .error)
                    Button("Try Again", systemImage: "arrow.clockwise") { generate() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!appModel.canGenerateBase)
                }
            } else if let note = appModel.baseNote {
                StatusMessage(note)
            }
        }
    }

    private func generate() {
        Task {
            await appModel.generateBase()
            // A new surface is a sign the base is where they want it, like choosing one.
            if appModel.baseError == nil { appModel.confirmBase() }
        }
    }
}

private struct TemplateTile: View {
    let template: BaseTemplate
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                RoundedRectangle(cornerRadius: UI.smallCorner, style: .continuous)
                    .fill(template.swatch)
                    .frame(height: 64)
                    .overlay {
                        Image(systemName: template.symbol)
                            .font(.title3)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: UI.smallCorner, style: .continuous)
                            .strokeBorder(.white, lineWidth: isSelected ? 3 : 0)
                    }
                Text(template.name)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(RoundedRectangle(cornerRadius: UI.smallCorner))
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel("\(template.name) base")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Size

private struct SizeSection: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        @Bindable var appModel = appModel

        PanelSection("Size", symbol: "arrow.left.and.right.circle") {
            Text("\(Int(appModel.baseWidth)) cm across")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        } content: {
            HStack(spacing: 14) {
                Slider(value: $appModel.baseWidth, in: BaseSizeLimits.range, step: BaseSizeLimits.step) {
                    Text("Base diameter")
                } minimumValueLabel: {
                    Image(systemName: "circle").font(.caption2)
                } maximumValueLabel: {
                    Image(systemName: "circle").font(.body)
                } onEditingChanged: { isEditing in
                    if isEditing { appModel.beginBaseResize() }
                }
                .foregroundStyle(.secondary)
                .accessibilityValue("\(Int(appModel.baseWidth)) centimeters across")

                if appModel.tablePlacement == .onTable {
                    Button("Fit Table") { appModel.fitBaseToTable() }
                        .buttonStyle(.bordered)
                        .help("Size the base to fit the table")
                }
            }
        }
    }
}

#Preview(windowStyle: .automatic) {
    SetPanel()
        .environment(AppModel())
        .padding()
        .frame(width: UI.panelSize.width, height: UI.panelSize.height)
}

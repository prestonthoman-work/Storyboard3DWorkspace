//
//  ObjectToolbar.swift
//  Storyboard3DWorkspace
//

import SwiftUI

/// Floats above the selected object in the scene. It always shows the object's name, its lock
/// (and the way to change it), and Pose for characters. While customizing it adds duplicate,
/// recolor, delete, and a way to open the object's full settings in the panel.
struct ObjectToolbar: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openWindow) private var openWindow
    @State private var isShowingColors = false

    var body: some View {
        if let selected = appModel.selectedObject {
            let isProtected = appModel.isProtected(selected.id)

            VStack(spacing: 8) {
                if isShowingColors && appModel.isCustomizing && !isProtected {
                    colorRow(selected: selected.recipe.colorName)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if isProtected {
                    lockNote
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                HStack(spacing: 4) {
                    Text(selected.name)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 10)

                    if appModel.isSelectedObjectCharacter && !appModel.isPoseStudioOpen {
                        Button("Pose", systemImage: "figure.walk.motion") {
                            openWindow(id: PoseStudioView.windowID)
                        }
                        .help("Pose this character in the Pose Studio")
                    }
                    if appModel.isCustomizing {
                        Button("Duplicate", systemImage: "plus.square.on.square") {
                            appModel.duplicateSelectedObject()
                        }
                        .disabled(!appModel.canAddObjects)
                        if selected.recipe.canRecolor {
                            Button("Color", systemImage: "paintpalette") {
                                withAnimation(.snappy) { isShowingColors.toggle() }
                            }
                            .symbolVariant(isShowingColors ? .fill : .none)
                            .disabled(isProtected)
                            .help("Change color (or double-tap the object)")
                        }
                        Button("Show in Panel", systemImage: "slider.horizontal.3") {
                            appModel.showSelectedObjectInPanel()
                        }
                        .help("Open this object's settings in Customize")
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            appModel.deleteSelectedObject()
                        }
                        .disabled(isProtected)
                    }
                    ObjectLockButton(id: selected.id)
                    Button("Done", systemImage: "xmark") {
                        appModel.selectObject(nil)
                    }
                    .help("Deselect")
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .padding(6)
                .glassBackgroundEffect(in: Capsule())
            }
            .animation(.snappy, value: isProtected)
            .onChange(of: appModel.selectedObjectID) { isShowingColors = false }
        }
    }

    /// Why it won't move, and the way to change that.
    private var lockNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .foregroundStyle(.orange)
                .symbolEffect(.bounce, value: appModel.lockNudge)
            Text(appModel.isSceneLocked ? "Scene locked" : "Locked")
                .font(.callout.weight(.semibold))
            if appModel.isSceneLocked {
                Button("Unlock Scene") {
                    withAnimation(.snappy) { appModel.setSceneLocked(false) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassBackgroundEffect(in: Capsule())
        .accessibilityElement(children: .combine)
    }

    private func colorRow(selected: String?) -> some View {
        HStack(spacing: 6) {
            swatch(nil, color: nil, isSelected: selected == nil)
            ForEach(SampleObjectCatalog.colorNames, id: \.self) { name in
                swatch(name, color: SampleObjectCatalog.color(named: name).map(Color.init(uiColor:)), isSelected: selected == name)
            }
        }
        .padding(8)
        .glassBackgroundEffect(in: Capsule())
    }

    private func swatch(_ name: String?, color: Color?, isSelected: Bool) -> some View {
        Button {
            appModel.recolorSelectedObject(name)
        } label: {
            Circle()
                .fill(color.map(AnyShapeStyle.init) ?? AnyShapeStyle(.quaternary))
                .frame(width: 26, height: 26)
                .overlay {
                    if name == nil { Image(systemName: "arrow.uturn.backward").font(.caption2) }
                }
                .overlay { Circle().strokeBorder(.white, lineWidth: isSelected ? 2.5 : 0) }
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(name?.capitalized ?? "Original colors")
    }
}

//
//  ComposePanel.swift
//  Storyboard3DWorkspace
//

import PhotosUI
import SwiftUI

/// Compose Shot, in two columns, so the shot stays in view while it's adjusted:
/// - the shot itself: the live preview (in the frame's own shape), and Take Photo;
/// - beside it, the controls that shape it: lens and frame, where the camera stands and
///   points, the photographic background, then lighting and the advanced settings.
/// Only the controls scroll; the preview never moves out of sight.
struct ComposePanel: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        VStack(alignment: .leading, spacing: UI.sectionSpacing) {
            HStack(alignment: .top, spacing: UI.composeColumnSpacing) {
                ShotColumn()
                    .frame(width: UI.composePreviewColumnWidth)
                    .frame(maxHeight: .infinity, alignment: .top)

                PanelScroll {
                    LensAndFrameSection()
                    PositionSection()
                    BackgroundSection()
                    LightingSection()
                    if let keyframe = appModel.captureTarget?.keyframe, appModel.photos.photos(for: keyframe.id).count > 1 {
                        ShotPhotoStrip(keyframeID: keyframe.id)
                            .padding(UI.sectionPadding)
                            .platter()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }

            ActionBar {
                Label("Pinch the camera in the set and drag to move it.", systemImage: "hand.pinch")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button {
                    withAnimation(.smooth) { appModel.finishComposingShot() }
                } label: {
                    Label("Done", systemImage: "checkmark")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .help(appModel.isShotChanged
                      ? "Save the camera to \(appModel.captureTarget.map { appModel.shotName($0.keyframe.id) } ?? "this shot") and put it away"
                      : "Put the camera away")
            }
        }
        .onAppear { appModel.startShotPreview() }
        .onDisappear { appModel.stopShotPreview() }
    }
}

/// The shot: which one, the live preview filling the column, any unsaved change, and Take
/// Photo, the panel's main action.
private struct ShotColumn: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Compose Shot")
                    .font(.title2.weight(.bold))
                Spacer(minLength: 8)
                ShotChooser()
            }
            ShotPreview()
                .frame(maxHeight: .infinity)
            ShotChangeBar()
            if let notice = appModel.shotCameraNotice {
                StatusMessage(notice, symbol: "camera.viewfinder")
            }
            TakePhotoRow()
        }
        .padding(UI.sectionPadding)
        .frame(maxHeight: .infinity, alignment: .top)
        .platter()
    }
}

// MARK: - Preview

/// What the shot camera sees, live, in the frame's own shape (only the picture, not the bars
/// a photo has around it), with optional thirds lines. Rendered from the shot camera, not the
/// headset, so looking around doesn't change it. Labels sit in the stage's corners, outside a
/// narrow picture where they can.
private struct ShotPreview: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let format = appModel.shotCamera.format
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(.black.opacity(0.35))
            picture(format: format)
                .aspectRatio(CGFloat(format.aspect), contentMode: .fit)
                .padding(format.pillarFraction > 0 ? 8 : 0)
                .animation(.smooth(duration: 0.25), value: format)
        }
        // Hugs a wide picture; a narrow one sits in a 16:9 stage with room for the labels beside it.
        .aspectRatio(max(CGFloat(format.aspect), 16 / 9), contentMode: .fit)
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                Circle()
                    .fill(appModel.isCapturing ? Color.red : Color.green)
                    .frame(width: 7, height: 7)
                Text(appModel.isCapturing ? "Taking photo" : "Live")
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.black.opacity(0.5), in: Capsule())
            .padding(10)
        }
        .overlay(alignment: .topTrailing) {
            Text(appModel.shotCamera.summary)
                .font(.caption.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.black.opacity(0.5), in: Capsule())
                .padding(10)
                .accessibilityLabel("Lens and frame: \(appModel.shotCamera.summary)")
        }
        .overlay(alignment: .bottomLeading) {
            if appModel.captureLook.depthOfField != nil {
                Label("Depth of field shows in the photo", systemImage: "camera.filters")
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.5), in: Capsule())
                    .padding(10)
            }
        }
        .overlay {
            if appModel.isCapturing {
                ProgressView("Developing…")
                    .padding(14)
                    .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: UI.smallCorner))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The picture area: the latest frame, fitted (never stretched) into the frame's shape,
    /// with its edge drawn so the shape reads even when the shot is dark.
    private func picture(format: FrameFormat) -> some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.5))
            if let image = appModel.shotPreview.image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .accessibilityLabel("Live preview of the shot")
            } else if appModel.shotPreview.failed {
                Label("The preview couldn't be drawn. Take Photo still works.", systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding()
            } else if appModel.background == nil {
                ProgressView("Loading the background…")
            } else {
                ProgressView("Starting the preview…")
            }
        }
        .overlay {
            if appModel.showsThirds {
                ThirdsGuide()
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            Rectangle().strokeBorder(.white.opacity(0.25), lineWidth: 1)
        }
    }
}

/// Rule-of-thirds lines across the picture. A guide only: never in photos.
struct ThirdsGuide: View {
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Path { path in
                for third in [1.0 / 3, 2.0 / 3] {
                    let x = size.width * third
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    let y = size.height * third
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                }
            }
            .stroke(.white.opacity(0.35), lineWidth: 1)
        }
    }
}

// MARK: - Shot changes

/// Shown when the camera differs from the selected shot's saved composition: what changed and
/// how to keep it (Update) or drop it (Revert). Done and taking a photo also keep it.
struct ShotChangeBar: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        if appModel.isShotChanged, let id = appModel.animator.selectedKeyframeID {
            HStack(spacing: 10) {
                Label("Camera changed for \(appModel.shotName(id))", systemImage: "camera.badge.ellipsis")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Revert", systemImage: "arrow.uturn.backward") { appModel.revertShot() }
                    .help("Put the camera back to \(appModel.shotName(id))'s saved shot")
                Button("Update \(appModel.shotCode(id))", systemImage: "checkmark") { appModel.updateSelectedShot() }
                    .buttonStyle(.borderedProminent)
                    .help("Save this camera position, aim, lens and frame to \(appModel.shotName(id))")
            }
            .controlSize(.small)
            .transition(.opacity)
        }
    }
}

// MARK: - Take Photo

/// The panel's primary action.
private struct TakePhotoRow: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                ShutterButton(size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Take Photo")
                        .font(.headline)
                    Text(appModel.captureTarget.map { "Becomes \(appModel.shotName($0.keyframe.id))'s picture and saves this camera to it." }
                         ?? "Choose a shot to photograph.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            CaptureStatusLine()
        }
    }
}

// MARK: - Lens and frame

/// Focal length by name, frame shape, and the thirds guide.
private struct LensAndFrameSection: View {
    @Environment(AppModel.self) private var appModel

    /// The frame shapes offered here; the rest are in Lighting & More → camera settings.
    private static let formats: [FrameFormat] = [.widescreen, .scope, .academy, .vertical]

    var body: some View {
        @Bindable var appModel = appModel

        PanelSection("Lens & Frame", symbol: "camera.aperture") {
            Text(appModel.captureLens.label)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        } content: {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(CaptureLens.presets) { lens in
                    Button {
                        appModel.beginShotCameraEdit()
                        appModel.captureLens = lens
                    } label: {
                        VStack(spacing: 1) {
                            Text("\(lens.focalLength)")
                                .font(.callout.weight(.semibold).monospacedDigit())
                            Text(Self.name(for: lens))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle(radius: 10))
                    .tint(lens == appModel.captureLens ? .accentColor : nil)
                    .accessibilityLabel("\(lens.label), \(Self.name(for: lens))")
                    .accessibilityAddTraits(lens == appModel.captureLens ? .isSelected : [])
                }
            }

            Picker("Frame", selection: Binding(
                get: { appModel.shotCamera.format },
                set: { format in
                    appModel.beginShotCameraEdit()
                    appModel.captureLook.format = format
                })) {
                ForEach(Self.formats + (Self.formats.contains(appModel.shotCamera.format) ? [] : [appModel.shotCamera.format])) { format in
                    Text(format.label).tag(format)
                }
            }
            .pickerStyle(.segmented)
            .help("The frame's shape. Narrower shapes get bars at the sides; wider ones, bars above and below.")

            Toggle("Thirds Guide", systemImage: "squareshape.split.3x3", isOn: $appModel.showsThirds)
                .font(.callout)
                .help("Rule-of-thirds lines over the live preview. They never appear in the photo.")
        }
    }

    static func name(for lens: CaptureLens) -> String {
        switch lens.focalLength {
        case ..<21: "Ultra Wide"
        case ..<30: "Wide"
        case ..<43: "Standard"
        case ..<70: "Normal"
        case ..<110: "Portrait"
        default: "Telephoto"
        }
    }
}

// MARK: - Position and aim

/// Where the camera stands and points: pan, tilt, height and distance (each with a slider and
/// steps), plus Aim at Subject, Use My View and Reset.
private struct PositionSection: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        PanelSection("Position & Aim", symbol: "move.3d") {
            EmptyView()
        } content: {
            VStack(spacing: 10) {
                AdjustRow(title: "Pan", value: Double(appModel.shotPan), range: -180...180, step: 5,
                          text: Self.degrees(appModel.shotPan), help: "Turn the camera left or right") {
                    appModel.shotPan = Float($0)
                } nudge: { appModel.nudgeShot(pan: Float($0)) }
                AdjustRow(title: "Tilt", value: Double(appModel.shotTilt),
                          range: Double(ShotCamera.tiltRange.lowerBound)...Double(ShotCamera.tiltRange.upperBound), step: 3,
                          text: Self.degrees(appModel.shotTilt), help: "Tilt the camera up or down") {
                    appModel.shotTilt = Float($0)
                } nudge: { appModel.nudgeShot(tilt: Float($0)) }
                AdjustRow(title: "Height", value: Double(appModel.shotHeight),
                          range: Double(AppModel.shotHeightRange.lowerBound)...Double(AppModel.shotHeightRange.upperBound), step: 0.01,
                          text: Self.centimeters(appModel.shotHeight), help: "Raise or lower the camera above the set") {
                    appModel.shotHeight = Float($0)
                } nudge: { appModel.nudgeShot(height: Float($0)) }
                AdjustRow(title: "Distance", value: Double(appModel.shotDistance),
                          range: Double(AppModel.shotDistanceRange.lowerBound)...Double(AppModel.shotDistanceRange.upperBound), step: 0.02,
                          text: Self.centimeters(appModel.shotDistance),
                          help: "Move the camera toward or away from \(appModel.shotSubjectName), keeping its aim") {
                    appModel.shotDistance = Float($0)
                } nudge: { appModel.nudgeShot(distance: Float($0)) }
                Text("Distance is measured to \(appModel.shotSubjectName). Select a character to measure to them.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Secondary actions: quiet, and grouped with the controls they replace.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { placementButtons }
                VStack(alignment: .leading, spacing: 8) { placementButtons }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(appModel.isCapturing)
        }
    }

    @ViewBuilder private var placementButtons: some View {
        Button("Aim at Subject", systemImage: "scope") { appModel.aimShotCameraAtSubject() }
            .help("Point the camera at \(appModel.shotSubjectName)")
        Button("Use My View", systemImage: "person.crop.square") { appModel.useMyView() }
            .help("Place the camera where you're standing, facing where you look. It won't follow your head afterward.")
        Button("Reset", systemImage: "arrow.counterclockwise") { appModel.resetShotCamera() }
            .help("Back to the standard view from the front of the set, keeping the lens, frame and background")
    }

    static func degrees(_ value: Float) -> String {
        "\(Int(value.rounded()))°"
    }

    static func centimeters(_ meters: Float) -> String {
        (Double(meters) * 100).formatted(.number.precision(.fractionLength(1))) + " cm"
    }
}

/// One adjustable value: its name and reading, a slider, and − / + steps. A slider drag or a
/// step undoes as one change.
private struct AdjustRow: View {
    @Environment(AppModel.self) private var appModel
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let text: String
    let help: String
    let set: (Double) -> Void
    let nudge: (Double) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .fixedSize()
                .frame(width: 66, alignment: .leading)
            Button("Less", systemImage: "minus") { nudge(-step) }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .accessibilityLabel("Decrease \(title)")
            Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: set),
                   in: range) { editing in
                if editing { appModel.beginShotCameraEdit() }
            }
            .accessibilityLabel(title)
            .accessibilityValue(text)
            Button("More", systemImage: "plus") { nudge(step) }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .accessibilityLabel("Increase \(title)")
            Text(text)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .disabled(appModel.isCapturing)
        .help(help)
    }
}

// MARK: - Background

/// The photographic backdrop the shot camera sees behind the set: the built-in sky, plain
/// studio tones, or an image (from Photos, Files, or one already used in this project).
/// Changes show in the preview right away and are saved with the shot.
private struct BackgroundSection: View {
    @Environment(AppModel.self) private var appModel
    @State private var photoSelection: PhotosPickerItem?
    @State private var isImportingFile = false
    @State private var showsFraming = false

    private static let columns = [GridItem(.adaptive(minimum: 68, maximum: 96), spacing: 8)]

    var body: some View {
        let current = appModel.currentBackdrop
        PanelSection("Background", symbol: "photo") {
            Text(appModel.backdrops.name(for: current.source))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        } content: {
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 8) {
                BackdropTile(source: .sky, current: current.source)
                ForEach(NeutralBackdrop.allCases) { tone in
                    BackdropTile(source: .neutral(tone), current: current.source)
                }
                ForEach(appModel.backdrops.imported) { entry in
                    BackdropTile(source: .image(entry.id), current: current.source)
                }
                PhotosPicker(selection: $photoSelection, matching: .images) {
                    AddTile(title: "Photos", symbol: "photo.on.rectangle")
                }
                .buttonStyle(.plain)
                .help("Use a photo from your library")
                Button { isImportingFile = true } label: {
                    AddTile(title: "Files", symbol: "folder")
                }
                .buttonStyle(.plain)
                .help("Use an image file")
            }
            .disabled(appModel.isLoadingBackground || appModel.isCapturing)
            .overlay {
                if appModel.isLoadingBackground { ProgressView() }
            }

            if current.canAdjustFraming {
                DisclosureGroup(isExpanded: $showsFraming) {
                    FramingControls()
                        .padding(.top, 8)
                } label: {
                    HStack {
                        Text("Adjust Framing")
                        if current.isFramingAdjusted {
                            Text("Adjusted")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.callout.weight(.medium))
                }
            }

            if let error = appModel.backgroundError {
                StatusMessage(error, kind: .error)
            }
        }
        .onChange(of: photoSelection) { _, item in
            guard let item else { return }
            Task { await importPhoto(item) }
        }
        .fileImporter(isPresented: $isImportingFile, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url):
                Task { await appModel.importBackground(fileAt: url) }
            case .failure(let error):
                appModel.reportBackgroundError(error.localizedDescription)
            }
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) async {
        defer { photoSelection = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                appModel.reportBackgroundError("That photo couldn't be loaded.")
                return
            }
            await appModel.importBackground(data: data, name: "Photo", source: .photos)
        } catch {
            appModel.reportBackgroundError("That photo couldn't be loaded.")
        }
    }
}

/// One backdrop to choose: its picture and name, outlined when it's the shot's.
private struct BackdropTile: View {
    @Environment(AppModel.self) private var appModel
    let source: ShotBackdrop.Source
    let current: ShotBackdrop.Source

    var body: some View {
        let isSelected = source == current
        let name = appModel.backdrops.name(for: source)
        Button {
            withAnimation(.snappy) { appModel.chooseBackdrop(source) }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary)
                    if let image = appModel.backdrops.image(for: source) {
                        Image(uiImage: image.preview)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isSelected ? Color.white : Color.white.opacity(0.12), lineWidth: isSelected ? 3 : 1)
                }
                Text(name)
                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .disabled(appModel.backdrops.image(for: source) == nil)
        .accessibilityLabel("\(name) background")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Bring in a new image.
private struct AddTile: View {
    let title: String
    let symbol: String

    var body: some View {
        VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .frame(height: 44)
                .overlay { Image(systemName: symbol).font(.callout) }
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .hoverEffect()
    }
}

/// Zoom and position for an image backdrop, so the right part of it sits behind the set. It
/// always fills the frame without stretching, so these can't open a gap or distort it.
private struct FramingControls: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row("Zoom", value: Double(appModel.backdropZoom),
                range: Double(ShotBackdrop.zoomRange.lowerBound)...Double(ShotBackdrop.zoomRange.upperBound),
                text: String(format: "%.1f×", appModel.backdropZoom)) { appModel.backdropZoom = Float($0) }
            row("Across", value: Double(appModel.backdropOffset.x), range: -1...1,
                text: Self.percent(appModel.backdropOffset.x)) { appModel.backdropOffset.x = Float($0) }
            row("Up/Down", value: Double(appModel.backdropOffset.y), range: -1...1,
                text: Self.percent(appModel.backdropOffset.y)) { appModel.backdropOffset.y = Float($0) }
            HStack {
                Text("Across and Up/Down move the image only where it's larger than the frame.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Center", systemImage: "arrow.counterclockwise") { appModel.resetBackdropFraming() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!appModel.currentBackdrop.isFramingAdjusted)
                    .help("Fill the frame with the image, centered")
            }
        }
        .disabled(appModel.isCapturing)
    }

    private func row(_ title: String, value: Double, range: ClosedRange<Double>, text: String,
                     set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.callout)
                .frame(width: 70, alignment: .leading)
            Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: set), in: range) { editing in
                if editing { appModel.beginShotCameraEdit() }
            }
            .accessibilityLabel("Background \(title)")
            .accessibilityValue(text)
            Text(text)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 50, alignment: .trailing)
        }
    }

    static func percent(_ value: Float) -> String {
        let percent = Int((value * 100).rounded())
        return percent == 0 ? "0" : String(format: "%+d", percent)
    }
}

// MARK: - Lighting and more

/// Lighting and the advanced camera settings, tucked away: they matter less than framing.
private struct LightingSection: View {
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DisclosureGroup(isExpanded: $isExpanded) {
                CaptureControls()
                    .padding(.top, 12)
            } label: {
                Label("Lighting & More", systemImage: "slider.horizontal.3")
                    .font(.headline)
            }
        }
        .padding(UI.sectionPadding)
        .platter()
    }
}

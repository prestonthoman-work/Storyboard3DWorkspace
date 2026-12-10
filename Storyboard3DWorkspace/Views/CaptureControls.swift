//
//  CaptureControls.swift
//  Storyboard3DWorkspace
//

import SwiftUI

/// Lighting and the advanced camera settings (any focal length, every frame shape, depth of
/// field, film grade), under Lighting & More while composing a shot.
struct CaptureControls: View {
    @Environment(AppModel.self) private var appModel
    @State private var isShowingCameraSettings = false

    private var cameraSummary: String {
        var parts = [appModel.captureLens.label, appModel.captureLook.format.label]
        if let depthOfField = appModel.captureLook.depthOfField { parts.append(depthOfField.label) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        @Bindable var appModel = appModel

        HStack(spacing: 10) {
            Menu {
                Picker("Lighting", selection: $appModel.captureLighting) {
                    ForEach(LightingPreset.allCases) { preset in
                        Label(preset.name, systemImage: preset.symbol).tag(preset)
                    }
                }
                Toggle("Preview in Your Space", systemImage: "eye", isOn: $appModel.isLightingPreviewOn)
            } label: {
                Label(appModel.captureLighting.name, systemImage: appModel.captureLighting.symbol)
            }
            .help("Lighting for the captured photo")

            Button {
                isShowingCameraSettings = true
            } label: {
                Label(cameraSummary, systemImage: "camera.aperture")
                    .monospacedDigit()
            }
            .help("Lens, frame shape, depth of field, and film grade")
            .popover(isPresented: $isShowingCameraSettings, arrowEdge: .bottom) {
                CameraSettings()
                    .environment(appModel)
            }

            Spacer(minLength: 0)
        }
    }
}

/// The capture camera's settings: focal length, frame shape, depth of field, and film grade.
private struct CameraSettings: View {
    @Environment(AppModel.self) private var appModel
    @State private var preview: UIImage?

    /// The focal-length slider moves on a log scale, so wide lenses (where a few millimeters
    /// matter a lot) get as much room as telephoto ones.
    private var logFocalLength: Binding<Double> {
        Binding {
            log(Double(appModel.captureLens.focalLength))
        } set: { value in
            let lens = CaptureLens(Int(exp(value).rounded()))
            if lens != appModel.captureLens { appModel.captureLens = lens }
        }
    }

    private var isDepthOfFieldOn: Binding<Bool> {
        Binding {
            appModel.captureLook.depthOfField != nil
        } set: { isOn in
            appModel.captureLook.depthOfField = isOn ? DepthOfField() : nil
        }
    }

    var body: some View {
        @Bindable var appModel = appModel

        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Focal Length").font(.headline)
                    Spacer()
                    Text(appModel.captureLens.label)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                // Lens and frame are part of the shot camera, so each change is its own undo step
                // (a whole slider drag undoes at once), as in Compose Shot's Lens & Frame.
                Slider(value: logFocalLength,
                       in: log(Double(CaptureLens.range.lowerBound))...log(Double(CaptureLens.range.upperBound))) { editing in
                    if editing { appModel.beginShotCameraEdit() }
                }
                    .accessibilityLabel("Focal length")
                    .accessibilityValue(appModel.captureLens.label)
                HStack(spacing: 6) {
                    ForEach(CaptureLens.presets) { lens in
                        Button("\(lens.focalLength)") {
                            guard lens != appModel.captureLens else { return }
                            appModel.beginShotCameraEdit()
                            appModel.captureLens = lens
                        }
                            .buttonStyle(.bordered)
                            .tint(lens == appModel.captureLens ? .accentColor : nil)
                            .controlSize(.small)
                            .accessibilityLabel(lens.label)
                    }
                }
            }

            Picker("Frame", selection: Binding(
                get: { appModel.captureLook.format },
                set: { format in
                    guard format != appModel.captureLook.format else { return }
                    appModel.beginShotCameraEdit()
                    appModel.captureLook.format = format
                })) {
                ForEach(FrameFormat.allCases) { format in
                    Text("\(format.name)  \(format.label)").tag(format)
                }
            }
            .pickerStyle(.menu)

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Depth of Field", systemImage: "camera.filters", isOn: isDepthOfFieldOn)
                    .font(.headline)
                if let depthOfField = appModel.captureLook.depthOfField {
                    Picker("Aperture", selection: Binding(
                        get: { depthOfField.fStop },
                        set: { appModel.captureLook.depthOfField?.fStop = $0 })) {
                        ForEach(DepthOfField.fStops, id: \.self) { stop in
                            Text(DepthOfField.label(for: stop)).tag(stop)
                        }
                    }
                    .pickerStyle(.menu)
                    Picker("Focus On", selection: Binding(
                        get: { depthOfField.focusObject },
                        set: { appModel.captureLook.depthOfField?.focusObject = $0 })) {
                        Text("Center of Frame").tag(ObjectID?.none)
                        ForEach(appModel.objects) { object in
                            Text(object.name).tag(ObjectID?.some(object.id))
                        }
                    }
                    .pickerStyle(.menu)
                    Text("Shows in photos and slideshows, not in the live preview. Turn it on for the animatic in Export.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Toggle("Film Grade", systemImage: "film", isOn: $appModel.captureLook.isFilmGraded)

            VStack(alignment: .leading, spacing: 8) {
                Button {
                    Task { preview = await appModel.renderCameraPreview() }
                } label: {
                    if appModel.isRenderingPreview {
                        Label("Rendering…", systemImage: "hourglass")
                    } else {
                        Label(preview == nil ? "Full-Quality Preview" : "Update Preview", systemImage: "eye")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(appModel.isRenderingPreview || appModel.background == nil)
                .help("A full-quality render from the shot camera with these settings, including depth of field")
                if let preview {
                    Image(uiImage: preview)
                        .resizable()
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityLabel("Preview of the shot")
                }
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}

/// The result of the last capture attempt, or an error.
struct CaptureStatusLine: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        ZStack(alignment: .leading) {
            status
                .id(appModel.captureStatus)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                        removal: .opacity))
        }
        .animation(.snappy, value: appModel.captureStatus)
    }

    @ViewBuilder
    private var status: some View {
        switch appModel.captureStatus {
        case .attached(let number):
            StatusMessage("Added to \(appModel.shotName(number: number))", kind: .success)
        case .retaken(let number):
            StatusMessage("Retook the photo for \(appModel.shotName(number: number)) from the same angle", kind: .success)
        case .libraryOnly:
            StatusMessage("Not added to a shot. Choose a shot in the storyboard, then take the photo again.", kind: .warning)
        case .saved:
            StatusMessage("Saved to Photos", kind: .success)
        case .failed(let message):
            HStack(spacing: 10) {
                StatusMessage(message, kind: .error)
                // The composition is kept, so the same shot can be tried again as framed.
                Button("Try Again", systemImage: "arrow.clockwise") { appModel.startCapture() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!appModel.canCapture)
                    .fixedSize()
            }
        case nil:
            EmptyView()
        }
    }
}

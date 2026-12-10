//
//  BackdropLibrary.swift
//  Storyboard3DWorkspace
//

import CoreGraphics
import Foundation
import Observation

/// The backdrops a project's shots can use: the built-in sky, the neutral tones, and images
/// imported into the project. Shots refer to them by `ShotBackdrop.Source`; this turns that
/// into an image to render.
///
/// The images are decoded once and kept, so switching backdrops, or rendering many shots
/// with different ones, never loads a file again.
@MainActor
@Observable
final class BackdropLibrary {
    /// An imported image, as saved in the project.
    struct Entry: Identifiable {
        /// The stored file's ID.
        let id: UUID
        let image: BackdropImage
    }

    /// The built-in sky, once it's been painted (it takes a moment, so it's done in the background).
    private(set) var sky: BackdropImage?
    /// Imported images, newest first.
    private(set) var imported: [Entry] = []
    /// The backdrop shots use until they choose one: the single backdrop the project had before
    /// shots chose their own, else the sky.
    var projectDefault: ShotBackdrop.Source = .sky

    @ObservationIgnored private var neutrals: [NeutralBackdrop: BackdropImage] = [:]

    // MARK: Resolving

    /// The image for a source; nil while the sky is still being painted, or for an image the
    /// project no longer has.
    func image(for source: ShotBackdrop.Source) -> BackdropImage? {
        switch source {
        case .sky: sky
        case .neutral(let tone): neutral(tone)
        case .image(let id): imported.first { $0.id == id }?.image
        }
    }

    /// What a shot's backdrop (nil for the project's) renders as, and the backdrop it
    /// actually is. An image whose file went missing falls back to the sky, keeping the
    /// framing. Nil only while the sky is being painted.
    func resolve(_ backdrop: ShotBackdrop?) -> (image: BackdropImage, backdrop: ShotBackdrop)? {
        let chosen = backdrop ?? ShotBackdrop(projectDefault)
        if let image = image(for: chosen.source) { return (image, chosen) }
        var fallback = chosen
        fallback.source = .sky
        return sky.map { ($0, fallback) }
    }

    /// The render input for a shot's backdrop.
    func renderBackdrop(for backdrop: ShotBackdrop?) -> CompositionRenderer.Backdrop? {
        resolve(backdrop).map { CompositionRenderer.Backdrop(image: $0.image.image, framing: $0.backdrop.framing) }
    }

    func name(for source: ShotBackdrop.Source) -> String {
        switch source {
        case .sky: "Sky"
        case .neutral(let tone): tone.name
        case .image(let id): imported.first { $0.id == id }?.image.name ?? "Missing Image"
        }
    }

    private func neutral(_ tone: NeutralBackdrop) -> BackdropImage? {
        if let made = neutrals[tone] { return made }
        guard let image = tone.makeImage() else { return nil }
        let made = BackdropImage(name: tone.name, source: .builtInSky, image: image)
        neutrals[tone] = made
        return made
    }

    // MARK: Changing

    func setSky(_ image: BackdropImage) {
        sky = image
    }

    /// Adds an imported image (newest first) and returns its ID.
    @discardableResult
    func add(_ image: BackdropImage, id: UUID = UUID()) -> UUID {
        imported.removeAll { $0.id == id }
        imported.insert(Entry(id: id, image: image), at: 0)
        return id
    }

    /// Keeps only the imported images in `ids` (the ones the project still uses).
    func keepOnly(_ ids: Set<UUID>) {
        imported.removeAll { !ids.contains($0.id) }
    }

    /// A new or different project: no imported images, and the sky as the default. The sky
    /// and tones are kept, since every project can use them.
    func reset() {
        imported = []
        projectDefault = .sky
    }
}

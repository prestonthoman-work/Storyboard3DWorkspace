//
//  ShotBackdrop.swift
//  Storyboard3DWorkspace
//

import CoreGraphics
import Foundation
import simd

/// The photographic backdrop behind a shot: what the shot camera sees beyond the set, in its
/// live preview and its photos. It isn't shown in the room. It's saved with the shot's camera
/// composition, so each shot keeps its own.
///
/// It always sits straight behind the set as the shot camera sees it, filling the frame
/// without stretching. `zoom` and `offset` choose which part of the image shows.
nonisolated struct ShotBackdrop: Codable, Hashable {
    enum Source: Codable, Hashable {
        /// The built-in painted sky.
        case sky
        /// A plain studio tone, for when a picture isn't wanted.
        case neutral(NeutralBackdrop)
        /// An image imported into the project, by its stored file's ID.
        case image(UUID)
    }

    var source: Source
    /// 1 fills the frame; larger crops in.
    var zoom: Float
    /// Which part of the image shows, from -1 to 1 on each axis (0 is centered; +x shows more
    /// of the right side, +y more of the top). Only matters where the image is larger than
    /// the frame.
    var offset: SIMD2<Float>

    static let zoomRange: ClosedRange<Float> = 1...3

    init(_ source: Source, zoom: Float = 1, offset: SIMD2<Float> = .zero) {
        self.source = source
        self.zoom = min(max(zoom, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        self.offset = simd_clamp(offset, SIMD2(repeating: -1), SIMD2(repeating: 1))
    }

    static let sky = ShotBackdrop(.sky)

    var framing: BackdropFraming { BackdropFraming(zoom: zoom, offset: offset) }

    /// Neutral tones are flat, so there's nothing to frame.
    var canAdjustFraming: Bool {
        if case .neutral = source { return false }
        return true
    }

    /// Zoomed or moved off center.
    var isFramingAdjusted: Bool { zoom > 1.001 || simd_length(offset) > 0.001 }

    // MARK: Saving

    private enum CodingKeys: String, CodingKey { case source, zoom, offset }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(try container.decode(Source.self, forKey: .source),
                  zoom: try container.decodeIfPresent(Float.self, forKey: .zoom) ?? 1,
                  offset: try container.decodeIfPresent(SIMD2<Float>.self, forKey: .offset) ?? .zero)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(source, forKey: .source)
        if zoom != 1 { try container.encode(zoom, forKey: .zoom) }
        if offset != .zero { try container.encode(offset, forKey: .offset) }
    }
}

/// How a backdrop image is placed in the frame: see `ShotBackdrop.zoom` and `offset`.
nonisolated struct BackdropFraming: Equatable, Hashable, Sendable {
    var zoom: Float = 1
    var offset: SIMD2<Float> = .zero

    static let centered = BackdropFraming()
}

/// Plain studio backdrops: a soft top-to-bottom gradient, like a lit paper sweep.
nonisolated enum NeutralBackdrop: String, Codable, CaseIterable, Identifiable {
    case gray
    case paper
    case charcoal

    var id: String { rawValue }

    var name: String {
        switch self {
        case .gray: "Studio Gray"
        case .paper: "Paper"
        case .charcoal: "Charcoal"
        }
    }

    /// Top and bottom colors (sRGB, 0–1).
    var colors: (top: SIMD3<Float>, bottom: SIMD3<Float>) {
        switch self {
        case .gray: ([0.62, 0.63, 0.65], [0.44, 0.45, 0.47])
        case .paper: ([0.93, 0.91, 0.87], [0.80, 0.77, 0.72])
        case .charcoal: ([0.20, 0.21, 0.23], [0.09, 0.09, 0.10])
        }
    }

    /// A small gradient image; the renderer stretches it smoothly across the frame.
    func makeImage() -> CGImage? {
        let width = 64, height = 256
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let (top, bottom) = colors
        let stops = [top, bottom].map { CGColor(srgbRed: CGFloat($0.x), green: CGFloat($0.y), blue: CGFloat($0.z), alpha: 1) }
        guard let gradient = CGGradient(colorsSpace: space, colors: stops as CFArray, locations: [0, 1]) else { return nil }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: .zero, options: [])
        return context.makeImage()
    }
}

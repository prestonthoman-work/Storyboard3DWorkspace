//
//  BackdropImage.swift
//  Storyboard3DWorkspace
//

import UIKit

/// A decoded backdrop image: what a shot camera sees behind the set.
struct BackdropImage {
    enum Source: String, Codable {
        case builtInSky
        case photos
        case files

        var label: String {
            switch self {
            case .builtInSky: "Built-in"
            case .photos: "From Photos"
            case .files: "From Files"
            }
        }
    }

    let name: String
    let source: Source
    let image: CGImage
    /// A small copy for choosers and thumbnails, so they never draw the full image.
    let preview: UIImage

    init(name: String, source: Source, image: CGImage) {
        self.name = name
        self.source = source
        self.image = image
        self.preview = Self.thumbnail(of: image)
    }

    private static func thumbnail(of image: CGImage, longestSide: CGFloat = 320) -> UIImage {
        let full = UIImage(cgImage: image)
        let scale = min(1, longestSide / CGFloat(max(image.width, image.height, 1)))
        guard scale < 1 else { return full }
        let size = CGSize(width: (CGFloat(image.width) * scale).rounded(), height: (CGFloat(image.height) * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            full.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

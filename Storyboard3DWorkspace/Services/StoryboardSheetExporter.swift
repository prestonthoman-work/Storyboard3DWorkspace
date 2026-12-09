//
//  StoryboardSheetExporter.swift
//  Storyboard3DWorkspace
//

import UIKit

/// Lays out keyframes as a printable storyboard: landscape US Letter pages with a grid of
/// panels laid out like a classic storyboard sheet. Each panel is a box with its scene and
/// panel number across the top, the picture, then Dialogue, Action / Posing, and Notes boxes.
enum StoryboardSheetExporter {
    struct Panel {
        let scene: Int
        /// The panel's number within its scene, counting from 1.
        let panel: Int
        /// The keyframe's primary photo, or nil to draw an empty frame.
        let image: UIImage?
        let note: String
        var dialogue = ""
        var action = ""
        var shotType: ShotType?
        /// The photo's camera settings, such as "35 mm · f/2 · 2.39:1".
        var camera: String?
    }

    /// How many shots fit on a page.
    enum Layout: Int, CaseIterable, Identifiable {
        case two = 2
        case six = 6
        case twelve = 12

        var id: Int { rawValue }
        var label: String { "\(rawValue) per page" }

        fileprivate var columns: Int { self == .two ? 2 : self == .six ? 3 : 4 }
        fileprivate var rows: Int { self == .two ? 1 : self == .six ? 2 : 3 }
        /// The height of each writing box: Dialogue, Action / Posing, and Notes.
        fileprivate var boxHeight: CGFloat { self == .two ? 76 : self == .six ? 34 : 22 }
        /// The scene and panel strip across the top of each panel.
        fileprivate var stripHeight: CGFloat { self == .twelve ? 14 : 18 }
        /// Everything in a panel but the picture.
        fileprivate func captionHeight(includingNotes: Bool) -> CGFloat {
            stripHeight + Panel.padding * 2 + (includingNotes ? boxHeight * 3 : 0)
        }
    }

    private static let page = CGRect(x: 0, y: 0, width: 792, height: 612)
    private static let margin: CGFloat = 36
    private static let gutter: CGFloat = 18
    private static let headerHeight: CGFloat = 52

    /// - Parameter imageAspect: Width ÷ height of each panel's picture: 16:9, or the frame
    ///   shape when exports are cut to it.
    static func export(title: String, panels: [Panel], layout: Layout, includeNotes: Bool,
                       imageAspect: CGFloat = 16 / 9, to url: URL) throws {
        let perPage = layout.rawValue
        let pageCount = max(1, Int((Double(panels.count) / Double(perPage)).rounded(.up)))
        let date = Date.now.formatted(date: .abbreviated, time: .omitted)
        let shots = panels.count == 1 ? "1 panel" : "\(panels.count) panels"

        let renderer = UIGraphicsPDFRenderer(bounds: page)
        try renderer.writePDF(to: url) { context in
            for pageIndex in 0..<pageCount {
                context.beginPage()
                drawHeader(title: title, detail: "\(date) · \(shots)", page: pageIndex + 1, of: pageCount)
                let pagePanels = panels.dropFirst(pageIndex * perPage).prefix(perPage)
                for (slot, panel) in pagePanels.enumerated() {
                    draw(panel, in: cell(at: slot, layout: layout, includeNotes: includeNotes, imageAspect: imageAspect),
                         layout: layout, imageAspect: imageAspect, includeNotes: includeNotes)
                }
            }
        }
    }

    private static func cell(at slot: Int, layout: Layout, includeNotes: Bool, imageAspect: CGFloat) -> CGRect {
        let width = (page.width - margin * 2 - gutter * CGFloat(layout.columns - 1)) / CGFloat(layout.columns)
        let imageHeight = imageSize(columnWidth: width, layout: layout, includeNotes: includeNotes, aspect: imageAspect).height
        let height = imageHeight + layout.captionHeight(includingNotes: includeNotes)
        let column = slot % layout.columns
        let row = slot / layout.columns
        return CGRect(x: margin + CGFloat(column) * (width + gutter),
                      y: margin + headerHeight + CGFloat(row) * (height + gutter),
                      width: width, height: height)
    }

    /// A panel's picture: as wide as its column, unless that makes the rows too tall for the
    /// page (tall frame shapes), in which case as tall as fits.
    private static func imageSize(columnWidth: CGFloat, layout: Layout, includeNotes: Bool, aspect: CGFloat) -> CGSize {
        let rowsHeight = page.height - margin * 2 - headerHeight - gutter * CGFloat(layout.rows - 1)
        let maxImageHeight = rowsHeight / CGFloat(layout.rows) - layout.captionHeight(includingNotes: includeNotes)
        let height = min((columnWidth - Panel.padding * 2) / aspect, maxImageHeight)
        return CGSize(width: height * aspect, height: height)
    }

    private static func drawHeader(title: String, detail: String, page pageNumber: Int, of pageCount: Int) {
        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 20, weight: .semibold),
            .foregroundColor: UIColor.black
        ]
        let detailAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 10),
            .foregroundColor: UIColor.darkGray
        ]
        title.draw(at: CGPoint(x: margin, y: margin), withAttributes: titleAttributes)
        detail.draw(at: CGPoint(x: margin, y: margin + 27), withAttributes: detailAttributes)

        let pageLabel = "Page \(pageNumber) of \(pageCount)" as NSString
        let size = pageLabel.size(withAttributes: detailAttributes)
        pageLabel.draw(at: CGPoint(x: page.width - margin - size.width, y: margin + 27), withAttributes: detailAttributes)
    }

    private static func draw(_ panel: Panel, in cell: CGRect, layout: Layout, imageAspect: CGFloat, includeNotes: Bool) {
        let compact = layout == .twelve
        let padding = Panel.padding
        let ink = UIColor(white: 0.15, alpha: 1)
        let rule = UIColor(white: 0.55, alpha: 1)

        // The panel's outer box.
        ink.setStroke()
        let outline = UIBezierPath(rect: cell)
        outline.lineWidth = 1
        outline.stroke()

        // Across the top: SCENE 1 on the left, PANEL 2 in the middle, the framing on the right.
        let stripLabel: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: compact ? 7 : 8.5, weight: .heavy), .foregroundColor: ink
        ]
        let strip = CGRect(x: cell.minX, y: cell.minY, width: cell.width, height: layout.stripHeight)
        let textY = strip.midY - (stripLabel[.font] as! UIFont).lineHeight / 2
        ("SCENE \(panel.scene)" as NSString).draw(at: CGPoint(x: strip.minX + padding, y: textY), withAttributes: stripLabel)
        ("PANEL \(panel.panel)" as NSString).draw(at: CGPoint(x: strip.minX + strip.width * 0.4, y: textY), withAttributes: stripLabel)
        if let detail = panel.shotType?.name.uppercased() ?? panel.camera {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: compact ? 6.5 : 7.5, weight: .medium), .foregroundColor: UIColor.darkGray
            ]
            let text = detail as NSString
            let size = text.size(withAttributes: attributes)
            if strip.minX + strip.width * 0.4 + 44 + size.width < strip.maxX - padding {
                text.draw(at: CGPoint(x: strip.maxX - padding - size.width, y: strip.midY - size.height / 2),
                          withAttributes: attributes)
            }
        }
        line(from: CGPoint(x: cell.minX, y: strip.maxY), to: CGPoint(x: cell.maxX, y: strip.maxY), color: ink)

        // The picture, inside a dotted frame like the template's.
        let pictureArea = CGRect(x: cell.minX + padding, y: strip.maxY + padding, width: cell.width - padding * 2,
                                 height: cell.height - layout.captionHeight(includingNotes: includeNotes))
        let imageWidth = min(pictureArea.width, pictureArea.height * imageAspect)
        let frame = CGRect(x: pictureArea.midX - imageWidth / 2, y: pictureArea.minY,
                           width: imageWidth, height: imageWidth / imageAspect)
        let context = UIGraphicsGetCurrentContext()

        if let image = panel.image {
            context?.saveGState()
            context?.clip(to: frame)
            // Fill the frame, cropping any excess.
            let scale = max(frame.width / image.size.width, frame.height / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
                                  width: size.width, height: size.height))
            context?.restoreGState()
        } else {
            UIColor(white: 0.97, alpha: 1).setFill()
            UIRectFill(frame)
            let empty = "No photo yet" as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: compact ? 7 : 9), .foregroundColor: UIColor.gray
            ]
            let size = empty.size(withAttributes: attributes)
            empty.draw(at: CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2), withAttributes: attributes)
        }
        rule.setStroke()
        let border = UIBezierPath(rect: frame)
        border.lineWidth = 0.5
        border.setLineDash([1.5, 1.5], count: 2, phase: 0)
        border.stroke()

        guard includeNotes else { return }

        // DIALOGUE, ACTION / POSING, and NOTES, each in its own box with its label in the corner.
        let boxes = [("DIALOGUE:", panel.dialogue), ("ACTION / POSING:", panel.action), ("NOTES:", panel.note)]
        var top = cell.maxY - layout.boxHeight * CGFloat(boxes.count)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        for (label, text) in boxes {
            line(from: CGPoint(x: cell.minX, y: top), to: CGPoint(x: cell.maxX, y: top), color: ink)
            let body = NSMutableAttributedString(string: label + " ", attributes: [
                .font: UIFont.systemFont(ofSize: compact ? 6 : 7.5, weight: .heavy), .foregroundColor: ink,
                .paragraphStyle: paragraph
            ])
            body.append(NSAttributedString(string: text.trimmingCharacters(in: .whitespacesAndNewlines), attributes: [
                .font: UIFont.systemFont(ofSize: compact ? 6.5 : 8.5), .foregroundColor: UIColor.darkGray,
                .paragraphStyle: paragraph
            ]))
            let rect = CGRect(x: cell.minX + padding, y: top + (compact ? 2 : 4),
                              width: cell.width - padding * 2, height: layout.boxHeight - (compact ? 3 : 6))
            body.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            top += layout.boxHeight
        }
    }

    private static func line(from start: CGPoint, to end: CGPoint, color: UIColor) {
        color.setStroke()
        let path = UIBezierPath()
        path.move(to: start)
        path.addLine(to: end)
        path.lineWidth = 0.75
        path.stroke()
    }
}

extension StoryboardSheetExporter.Panel {
    /// Space between a panel's outer box and what's inside it.
    static let padding: CGFloat = 6
}

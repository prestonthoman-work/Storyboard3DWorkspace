//
//  BaseDesign.swift
//  Storyboard3DWorkspace
//

import Foundation

/// A base Claude designed from a prompt: the ground's colors and which kinds of scattered
/// detail sit on it, built in the same diorama style as the built-in templates (see
/// `BaseTemplateBuilder.make(_: BaseDesign)`). Matches `BaseDesign.schema`.
///
/// Colors are "#RRGGBB" hex strings; anything unreadable falls back to a neutral color, so
/// a design always builds.
nonisolated struct BaseDesign: Codable, Equatable, Hashable {
    /// How much of a scattered detail there is.
    enum Amount: String, Codable, CaseIterable {
        case none, sparse, some, lots
    }

    /// Paths across the base.
    enum Roads: String, Codable, CaseIterable {
        /// No roads.
        case none
        /// One road straight across, left to right.
        case straight
        /// Two roads crossing in the middle, with crosswalks.
        case crossing
    }

    var name: String
    /// The main ground color.
    var groundColor: String
    /// Irregular patches of slightly different ground (worn earth, lush spots, wet sand). 0 to 3.
    var patchColors: [String]

    var grass: Amount
    var grassColors: [String]
    var pebbles: Amount
    var pebbleColors: [String]
    var flowers: Amount
    var flowerColors: [String]

    /// Low mounds toward the rim (dunes, snow drifts, hillocks), in `moundColor`.
    var mounds: Bool
    var moundColor: String
    /// Rows of thin wind ripples across the ground (sand, snow).
    var ripples: Bool

    var roads: Roads
    var roadColor: String
    /// Painted center lines and crosswalks on the roads (off for dirt tracks).
    var roadMarkings: Bool

    /// Concentric rings of paving stones over the middle, like a town square.
    var paving: Bool
    var pavingColors: [String]

    // MARK: Prompt and schema

    static let instructions = """
        You design the round ground base of a miniature film set (a storyboarding tool), like a \
        model-railway diorama base about 60 cm across. Objects and characters are placed on it \
        afterwards, so keep the middle fairly open and put denser detail toward the rim.

        Choose the ground's color, up to three patch colors for subtle variation (worn earth, lush \
        or dry spots, wet sand), and how much grass, pebbles and flowers are scattered on it, each \
        with one to three colors. Mounds are low hills toward the rim (dunes, snow drifts, \
        hillocks). Ripples are rows of wind ripples (sand or snow). Roads can cross the base: \
        straight (one road left to right) or crossing (two roads meeting in the middle); give \
        asphalt a dark gray and dirt tracks a brown, and turn markings off for dirt. Paving lays \
        rings of stone tiles over the middle, like a town square.

        All colors are hex strings like "#7FA35B". Pick believable, slightly muted colors that \
        read well in soft studio light; avoid pure black, white and saturated primaries. Turn off \
        anything that doesn't belong (no flowers on a moon, no grass on a frozen lake). The name \
        is a short Title Case name, like "Snowy Clearing".
        """

    static var schema: [String: Any] {
        let color: [String: Any] = ["type": "string", "description": "Hex color like #7FA35B"]
        let colors: [String: Any] = ["type": "array", "items": color]
        let amount: [String: Any] = ["type": "string", "enum": Amount.allCases.map(\.rawValue)]
        let flag: [String: Any] = ["type": "boolean"]
        let properties: [String: Any] = [
            "name": ["type": "string"],
            "groundColor": color, "patchColors": colors,
            "grass": amount, "grassColors": colors,
            "pebbles": amount, "pebbleColors": colors,
            "flowers": amount, "flowerColors": colors,
            "mounds": flag, "moundColor": color, "ripples": flag,
            "roads": ["type": "string", "enum": Roads.allCases.map(\.rawValue)],
            "roadColor": color, "roadMarkings": flag,
            "paving": flag, "pavingColors": colors,
        ]
        return [
            "type": "object",
            "properties": properties,
            "required": Array(properties.keys).sorted(),
            "additionalProperties": false,
        ]
    }
}

extension BaseDesign.Amount {
    /// How many of each detail this amount scatters, relative to the Grass template's.
    nonisolated var scale: Float {
        switch self {
        case .none: 0
        case .sparse: 0.3
        case .some: 0.7
        case .lots: 1.2
        }
    }
}

//
//  ModelRecipeBuilder.swift
//  Storyboard3DWorkspace
//

import Foundation
import RealityKit

extension ModelRecipe {
    /// The name sample mode gives this content, such as "Red House".
    var defaultName: String? {
        let prefix = colorName.map { "\($0.capitalized) " } ?? ""
        switch self {
        case .sampleObject(let kind, _):
            return SampleObjectCatalog.Kind(rawValue: kind).map { prefix + $0.name }
        case .placeholder:
            return prefix + "Placeholder"
        case .baseTemplate(let name):
            return BaseTemplate(rawValue: name)?.name
        case .character(let kind, _, _):
            return CharacterKind(rawValue: kind).map { prefix + $0.name }
        case .importedModel(_, let name):
            return name
        case .generatedObject(let name, _, _):
            return prefix + name
        case .generatedBase(let design):
            return design.name
        }
    }

    /// The library object this was built from, for showing its thumbnail.
    var catalogKind: SampleObjectCatalog.Kind? {
        if case .sampleObject(let kind, _) = self { SampleObjectCatalog.Kind(rawValue: kind) } else { nil }
    }

    /// Rebuilds the content a recipe describes. Returns nil if it can't be rebuilt.
    func makeEntity() -> Entity? {
        switch self {
        case .sampleObject(let kind, let color):
            guard let kind = SampleObjectCatalog.Kind(rawValue: kind) else { return nil }
            return SampleObjectCatalog.make(kind, tint: SampleObjectCatalog.color(named: color))
        case .placeholder(let color):
            return SampleObjectCatalog.makePlaceholder(tint: SampleObjectCatalog.color(named: color))
        case .baseTemplate(let name):
            guard let template = BaseTemplate(rawValue: name) else { return nil }
            return BaseTemplateBuilder.make(template)
        case .character(let kind, let color, let proportions):
            guard let kind = CharacterKind(rawValue: kind) else { return nil }
            return CharacterBuilder.make(kind, proportions: proportions, tint: SampleObjectCatalog.color(named: color))
        case .importedModel(let fileID, _):
            // A gray box stands in for a model whose file couldn't be loaded, so the object
            // (and its place in every keyframe) isn't lost.
            return ImportedModels.instance(of: fileID) ?? SampleObjectCatalog.makePlaceholder(tint: nil)
        case .generatedObject(let name, let parts, let color):
            guard !parts.isEmpty else { return nil }
            return GeneratedObjectBuilder.make(name: name, parts: parts, tint: SampleObjectCatalog.color(named: color))
        case .generatedBase(let design):
            return BaseTemplateBuilder.make(design)
        }
    }
}

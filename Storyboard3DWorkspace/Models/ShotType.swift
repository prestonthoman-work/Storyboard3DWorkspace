//
//  ShotType.swift
//  Storyboard3DWorkspace
//

import Foundation

/// The standard framing vocabulary of a storyboard, so every panel says how it's shot.
enum ShotType: String, Codable, CaseIterable, Identifiable {
    case establishing
    case wide
    case medium
    case closeUp
    case extremeCloseUp
    case overTheShoulder
    case pointOfView
    case aerial

    var id: String { rawValue }

    var name: String {
        switch self {
        case .establishing: "Establishing"
        case .wide: "Wide"
        case .medium: "Medium"
        case .closeUp: "Close-Up"
        case .extremeCloseUp: "Extreme Close-Up"
        case .overTheShoulder: "Over the Shoulder"
        case .pointOfView: "Point of View"
        case .aerial: "Aerial"
        }
    }

    /// What the framing means in plain words, for anyone new to storyboards.
    var hint: String {
        switch self {
        case .establishing: "The whole place, so we know where we are"
        case .wide: "Everyone head to toe, with room around them"
        case .medium: "From the waist up"
        case .closeUp: "A face or one thing fills the frame"
        case .extremeCloseUp: "Just the eyes, a hand, or a small detail"
        case .overTheShoulder: "From behind one character, looking at another"
        case .pointOfView: "What a character sees, through their eyes"
        case .aerial: "Looking down from high above"
        }
    }

    var symbol: String {
        switch self {
        case .establishing: "building.2"
        case .wide: "rectangle.expand.vertical"
        case .medium: "person.crop.rectangle"
        case .closeUp: "person.crop.square"
        case .extremeCloseUp: "eye"
        case .overTheShoulder: "person.2"
        case .pointOfView: "eyes"
        case .aerial: "airplane"
        }
    }
}

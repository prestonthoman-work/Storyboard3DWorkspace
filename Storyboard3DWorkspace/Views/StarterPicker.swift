//
//  StarterPicker.swift
//  Storyboard3DWorkspace
//

import SwiftUI

/// The ways to begin a project: the prepared demo, blank, or one of the ready-made sets.
struct StarterPicker: View {
    var title: String?
    let action: (StarterScene) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                Text(title)
                    .font(.title2.weight(.bold))
                    .padding(.bottom, 4)
            }
            ForEach(StarterScene.allCases) { starter in
                Button {
                    action(starter)
                } label: {
                    HStack(spacing: 16) {
                        ZStack {
                            RoundedRectangle(cornerRadius: UI.smallCorner, style: .continuous)
                                .fill(starter.template.swatch.opacity(starter == .blank ? 0.25 : 0.85))
                            Image(systemName: starter.symbol)
                                .font(.title2)
                                .foregroundStyle(.white)
                        }
                        .frame(width: 64, height: 64)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(starter.name)
                                    .font(.headline)
                                if starter.isAnimated {
                                    Badge(text: "Ready to Play", symbol: "play.fill")
                                }
                            }
                            Text(starter.subtitle)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .platter()
                    .contentShape(RoundedRectangle(cornerRadius: UI.corner))
                }
                .buttonStyle(.plain)
                .hoverEffect()
            }
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }
}

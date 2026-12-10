//
//  ClaudeKeyButton.swift
//  Storyboard3DWorkspace
//

import SwiftUI

/// Connects, replaces or removes the Claude API key used to generate objects and bases.
///
/// Without a key it's a button that says what connecting does. With one, it says plainly that
/// Claude is connected and which key is in use (by its last four characters), so nobody types
/// it in again. The same key serves every tab.
struct ClaudeKeyButton: View {
    /// What this tab generates, for the button's title, like "Objects".
    let generates: String

    @Environment(AppModel.self) private var appModel
    @State private var isEditing = false

    var body: some View {
        Group {
            switch appModel.claudeKeyStatus {
            case .none:
                Button {
                    isEditing = true
                } label: {
                    Label("Connect Claude to Generate \(generates)", systemImage: "key")
                }
                .buttonStyle(.bordered)
                .help("Add an Anthropic API key so Claude designs \(generates.lowercased()) from your prompts")
            case .saved(let hint), .environment(let hint):
                ConnectedRow(hint: hint, isFromScheme: appModel.claudeKeyStatus == .environment(hint: hint)) {
                    isEditing = true
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            ClaudeKeySheet(isPresented: $isEditing)
        }
    }
}

/// "Claude connected", the key in use, and a small button to change it.
private struct ConnectedRow: View {
    let hint: String
    let isFromScheme: Bool
    let change: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .font(.title3)
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Claude connected")
                    .font(.callout.weight(.semibold))
                Text(isFromScheme
                     ? "Using the key from the Xcode scheme (\(hint))."
                     : "Using your saved key (\(hint)). No need to enter it again.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Change Key", action: change)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(12)
        .background(.green.opacity(0.12), in: RoundedRectangle(cornerRadius: UI.smallCorner, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct ClaudeKeySheet: View {
    @Binding var isPresented: Bool
    @Environment(AppModel.self) private var appModel
    @State private var key = ""
    @State private var problem: String?
    @State private var isChecking = false

    private var hasKey: Bool { appModel.claudeKeyStatus != .none }
    private var trimmedKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Claude API Key").font(.title2.bold())
            Text("With an Anthropic API key, Claude designs objects and bases from your prompts. Each generation is a separate request billed to your Anthropic account. The key is stored in this device's Keychain and works on every tab.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            switch appModel.claudeKeyStatus {
            case .none:
                EmptyView()
            case .saved(let hint):
                inUse("A key is already saved on this device (\(hint)). You don't need to enter it again. Only paste a key below to replace it.")
            case .environment(let hint):
                inUse("The key from the Xcode scheme (\(hint)) is in use. Paste a key below only to save a different one on this device.")
            }

            SecureField(hasKey ? "New key (optional)" : "sk-ant-…", text: $key)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if let problem {
                StatusMessage(problem, kind: .error)
            }
            HStack {
                if appModel.hasSavedClaudeKey {
                    Button("Remove Key", role: .destructive) {
                        appModel.removeClaudeKey()
                        isPresented = false
                    }
                }
                Spacer()
                Button(hasKey ? "Keep Current Key" : "Cancel") { isPresented = false }
                Button {
                    Task {
                        isChecking = true
                        let result = await appModel.connectClaude(key: key)
                        isChecking = false
                        problem = result.message
                        if result.saved && result.message == nil { isPresented = false }
                    }
                } label: {
                    if isChecking {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(hasKey ? "Replace Key" : "Connect")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isChecking || trimmedKey.isEmpty)
            }
        }
        .padding(32)
        .frame(width: 520)
    }

    private func inUse(_ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
        }
        .font(.callout)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.green.opacity(0.12), in: RoundedRectangle(cornerRadius: UI.smallCorner, style: .continuous))
    }
}

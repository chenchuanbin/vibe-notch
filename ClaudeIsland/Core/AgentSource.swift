//
//  AgentSource.swift
//  ClaudeIsland
//
//  Identifies which coding-agent CLI a session / usage figure comes from.
//  Kept free of SwiftUI so it can live in Core; colors are mapped in the UI layer.
//

import Foundation

nonisolated enum AgentSource: String, CaseIterable, Sendable {
    case claude
    case codex

    /// Human-facing name shown in the UI.
    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        }
    }

    /// Very short label for the collapsed notch ears.
    var shortLabel: String {
        switch self {
        case .claude: return "CL"
        case .codex: return "CX"
        }
    }
}

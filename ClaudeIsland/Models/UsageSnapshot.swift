//
//  UsageSnapshot.swift
//  ClaudeIsland
//
//  Cross-agent usage model. One rolling window (5-hour / weekly) of consumption.
//
//  Codex reports official `used_percent` + `resets_at` in its rollout logs, so
//  its figures are exact. Claude exposes no official remaining-quota locally, so
//  its 5-hour figure is ESTIMATED (tokens in the current 5h block vs. the highest
//  block seen so far) and flagged with `isEstimate`.
//

import Foundation

/// Usage for a single rolling window.
nonisolated struct WindowUsage: Equatable, Sendable {
    /// Percent of the window consumed, 0...100.
    var usedPercent: Double
    /// When the window resets (nil if unknown / already reset).
    var resetsAt: Date?
    /// True when the percentage is an estimate (Claude), false when official (Codex).
    var isEstimate: Bool
    /// Raw token count for the window, when known (Claude). nil for Codex.
    var usedTokens: Int?

    /// Percent remaining, 0...100.
    var remainingPercent: Double { max(0, min(100, 100 - usedPercent)) }
}

/// Usage for one agent (Claude or Codex).
nonisolated struct AgentUsage: Equatable, Sendable {
    var source: AgentSource
    /// 5-hour rolling window (both agents).
    var fiveHour: WindowUsage?
    /// Weekly window (Codex only; Claude leaves this nil).
    var weekly: WindowUsage?
    /// Whether the agent was producing output very recently.
    var isActive: Bool = false
    /// Plan label, e.g. Codex "prolite" (display only).
    var planType: String? = nil
}

/// Snapshot of both agents' usage at a point in time.
nonisolated struct UsageSnapshot: Equatable, Sendable {
    var claude: AgentUsage?
    var codex: AgentUsage?
    var updatedAt: Date?

    /// True when there's at least one window worth displaying.
    var hasAnything: Bool {
        claude?.fiveHour != nil || codex?.fiveHour != nil
    }
}

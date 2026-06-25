//
//  UsageBadgesView.swift
//  ClaudeIsland
//
//  Compact 5-hour usage badges for the notch ears (collapsed) and a fuller
//  overview block for the expanded instances view. Shows REMAINING percentage.
//  Claude figures are estimates (prefixed "~"); Codex figures are official.
//

import SwiftUI

// MARK: - Shared helpers

enum UsageStyle {
    static func color(for source: AgentSource) -> Color {
        switch source {
        case .claude: return TerminalColors.prompt   // Claude orange
        case .codex: return TerminalColors.cyan
        }
    }

    /// Text/bar color by how much is left.
    static func levelColor(remaining: Double, base: Color) -> Color {
        if remaining <= 10 { return TerminalColors.red }
        if remaining <= 25 { return TerminalColors.amber }
        return base
    }

    /// "4h32m" / "58m" / "3d" / "now"
    static func shortDuration(until date: Date, now: Date = Date()) -> String {
        let secs = Int(date.timeIntervalSince(now))
        if secs <= 0 { return "now" }
        let hours = secs / 3600
        let mins = (secs % 3600) / 60
        if hours >= 24 { return "\(hours / 24)d" }
        if hours > 0 { return "\(hours)h\(mins)m" }
        return "\(mins)m"
    }

    static func remainingText(_ window: WindowUsage, estimate: Bool) -> String {
        let prefix = estimate ? "~" : ""
        return "\(prefix)\(Int(window.remainingPercent.rounded()))%"
    }
}

// MARK: - Mini badge (collapsed notch ear)

/// Tiny dot + remaining% for a single agent. Sized for the notch ears.
struct UsageMiniBadge: View {
    let usage: AgentUsage

    var body: some View {
        if let window = usage.fiveHour {
            HStack(spacing: 3) {
                Circle()
                    .fill(UsageStyle.color(for: usage.source))
                    .frame(width: 5, height: 5)
                Text(UsageStyle.remainingText(window, estimate: window.isEstimate))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(
                        UsageStyle.levelColor(remaining: window.remainingPercent,
                                              base: .white.opacity(0.75))
                    )
                    .fixedSize()
            }
        }
    }
}

// MARK: - Overview (expanded instances view)

/// Full usage block: one row per agent (5h), plus Codex weekly when present.
struct UsageOverviewView: View {
    let snapshot: UsageSnapshot

    var body: some View {
        VStack(spacing: 6) {
            if let claude = snapshot.claude, claude.fiveHour != nil {
                AgentUsageRows(usage: claude)
            }
            if let codex = snapshot.codex, codex.fiveHour != nil {
                AgentUsageRows(usage: codex)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(TerminalColors.background)
        )
        .padding(.horizontal, 8)
    }
}

private struct AgentUsageRows: View {
    let usage: AgentUsage

    var body: some View {
        VStack(spacing: 4) {
            if let five = usage.fiveHour {
                WindowRow(
                    source: usage.source,
                    title: usage.source.displayName,
                    estimateBadge: five.isEstimate,
                    window: five,
                    showDot: true
                )
            }
            if let weekly = usage.weekly {
                WindowRow(
                    source: usage.source,
                    title: "weekly",
                    estimateBadge: false,
                    window: weekly,
                    showDot: false
                )
            }
        }
    }
}

private struct WindowRow: View {
    let source: AgentSource
    let title: String
    let estimateBadge: Bool
    let window: WindowUsage
    let showDot: Bool

    var body: some View {
        HStack(spacing: 8) {
            if showDot {
                Circle()
                    .fill(UsageStyle.color(for: source))
                    .frame(width: 7, height: 7)
            } else {
                Spacer().frame(width: 7)
            }

            Text(title)
                .font(.system(size: showDot ? 12 : 10, weight: showDot ? .medium : .regular))
                .foregroundColor(showDot ? .white.opacity(0.85) : .white.opacity(0.4))

            if estimateBadge {
                Text("est")
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.35))
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .background(TerminalColors.backgroundHover)
                    .cornerRadius(3)
            }

            Spacer(minLength: 6)

            ProgressBar(used: window.usedPercent, source: source)
                .frame(width: 56, height: 4)

            Text(UsageStyle.remainingText(window, estimate: window.isEstimate) + " left")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(UsageStyle.levelColor(remaining: window.remainingPercent,
                                                       base: .white.opacity(0.8)))
                .frame(width: 64, alignment: .trailing)

            if let resets = window.resetsAt {
                Text(UsageStyle.shortDuration(until: resets))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.35))
                    .frame(width: 38, alignment: .trailing)
            }
        }
    }
}

private struct ProgressBar: View {
    let used: Double          // 0...100
    let source: AgentSource

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(UsageStyle.levelColor(remaining: max(0, 100 - used),
                                                base: UsageStyle.color(for: source)))
                    .frame(width: geo.size.width * CGFloat(min(100, max(0, used)) / 100.0))
            }
        }
    }
}

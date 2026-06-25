//
//  ClaudeOfficialUsageReader.swift
//  ClaudeIsland
//
//  Reads Claude's OFFICIAL usage, written by the statusLine hook
//  (claude-island-statusline.py) to <claudeDir>/.vibe-notch-usage.json.
//
//  Claude Code only exposes rate_limits via the statusLine input JSON, so this
//  file is the bridge: exact used_percentage + resets_at for both the 5-hour
//  and 7-day windows. Returns nil when no official data exists yet — the caller
//  then falls back to the estimating aggregator.
//

import Foundation

nonisolated enum ClaudeOfficialUsageReader {

    static func read() -> AgentUsage? {
        let url = ClaudePaths.usageFile
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let five = window(json["five_hour"])
        let week = window(json["seven_day"])
        guard five != nil || week != nil else { return nil }

        let updatedAt = doubleValue(json["updated_at"]).map { Date(timeIntervalSince1970: $0) }
        let isActive = updatedAt.map { Date().timeIntervalSince($0) < 90 } ?? false

        return AgentUsage(source: .claude, fiveHour: five, weekly: week, isActive: isActive)
    }

    // MARK: - Helpers

    private static func window(_ obj: Any?) -> WindowUsage? {
        guard let dict = obj as? [String: Any],
              let used = doubleValue(dict["used_percentage"]) else { return nil }
        let resetsAt = doubleValue(dict["resets_at"]).map { Date(timeIntervalSince1970: $0) }
        // Window already elapsed → quota has reset, treat as fully available.
        if let r = resetsAt, r <= Date() {
            return WindowUsage(usedPercent: 0, resetsAt: nil, isEstimate: false, usedTokens: nil)
        }
        return WindowUsage(usedPercent: used, resetsAt: resetsAt, isEstimate: false, usedTokens: nil)
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber { return n.doubleValue }
        return nil
    }
}

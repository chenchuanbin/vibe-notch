//
//  CodexUsageReader.swift
//  ClaudeIsland
//
//  Reads official Codex usage straight from its rollout logs. Every turn Codex
//  writes an event_msg/token_count line carrying rate_limits:
//
//    {"type":"event_msg","payload":{"type":"token_count",
//      "info":{...},
//      "rate_limits":{
//        "primary":  {"used_percent":13.0,"window_minutes":300,"resets_at":1782212865},
//        "secondary":{"used_percent":5.0,"window_minutes":10080,"resets_at":1782526703},
//        "plan_type":"prolite"}}}
//
//  primary  = 5-hour window, secondary = weekly. Zero math required.
//

import Foundation

nonisolated enum CodexUsageReader {

    /// Read the latest rate_limits from the freshest rollout file. nil if Codex
    /// isn't installed or no token_count line is found.
    static func read() -> AgentUsage? {
        guard CodexPaths.isInstalled,
              let file = CodexPaths.latestRolloutFile() else { return nil }

        let mtime = CodexPaths.modDate(file)

        guard let handle = FileHandle(forReadingAtPath: file.path) else { return nil }
        defer { try? handle.close() }

        // rate_limits is written on every turn, so the tail always has the
        // latest. Read up to the last ~300KB to stay cheap on large sessions.
        let size = (try? handle.seekToEnd()) ?? 0
        let readSize = UInt64(min(Int(size), 300_000))
        if size > readSize {
            try? handle.seek(toOffset: size - readSize)
        } else {
            try? handle.seek(toOffset: 0)
        }
        guard let data = try? handle.readToEnd() else { return nil }
        // Tolerant decode: a multi-byte char split at the 300KB read boundary
        // becomes U+FFFD instead of nilling the whole tail.
        let text = String(decoding: data, as: UTF8.self)

        let lines = text.components(separatedBy: "\n")
        for line in lines.reversed() {
            guard line.contains("\"rate_limits\""), line.contains("token_count") else { continue }
            guard let lineData = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  let payload = json["payload"] as? [String: Any],
                  let rateLimits = payload["rate_limits"] as? [String: Any] else { continue }

            let isActive = Date().timeIntervalSince(mtime) < 90

            return AgentUsage(
                source: .codex,
                fiveHour: window(rateLimits["primary"]),
                weekly: window(rateLimits["secondary"]),
                isActive: isActive,
                planType: rateLimits["plan_type"] as? String
            )
        }
        return nil
    }

    // MARK: - Helpers

    private static func window(_ obj: Any?) -> WindowUsage? {
        guard let dict = obj as? [String: Any] else { return nil }
        guard let used = doubleValue(dict["used_percent"]) else { return nil }
        let resetsAt = doubleValue(dict["resets_at"]).map { Date(timeIntervalSince1970: $0) }
        return WindowUsage(usedPercent: used, resetsAt: resetsAt, isEstimate: false, usedTokens: nil)
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber { return n.doubleValue }
        return nil
    }
}

//
//  CodexPaths.swift
//  ClaudeIsland
//
//  Paths for the OpenAI Codex CLI (~/.codex). Mirrors ClaudePaths in spirit.
//

import Foundation

nonisolated enum CodexPaths {

    static var codexDir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    }

    /// Active session rollout files, nested as sessions/YYYY/MM/DD/rollout-*.jsonl
    static var sessionsDir: URL { codexDir.appendingPathComponent("sessions") }

    /// Finished sessions are moved here (flat).
    static var archivedSessionsDir: URL { codexDir.appendingPathComponent("archived_sessions") }

    /// True if Codex is installed (its config dir exists).
    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: codexDir.path)
    }

    /// The most recently modified rollout-*.jsonl across active and archived sessions.
    /// The latest file holds the freshest `rate_limits` snapshot for the account.
    static func latestRolloutFile() -> URL? {
        // ponytail: recursive enumerate; session dirs are small. Switch to a
        // layered YYYY/MM/DD descent if this ever shows up in a profile.
        let active = latestRollout(under: sessionsDir)
        let archived = latestRollout(under: archivedSessionsDir)
        return [active, archived]
            .compactMap { $0 }
            .max { modDate($0) < modDate($1) }
    }

    // MARK: - Helpers

    private static func latestRollout(under dir: URL) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dir.path),
              let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else { return nil }

        var best: URL?
        var bestDate = Date.distantPast
        for case let url as URL in enumerator {
            guard url.pathExtension == "jsonl",
                  url.lastPathComponent.hasPrefix("rollout-") else { continue }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            if date > bestDate {
                bestDate = date
                best = url
            }
        }
        return best
    }

    static func modDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? .distantPast
    }
}

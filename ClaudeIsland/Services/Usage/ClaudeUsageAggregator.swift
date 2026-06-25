//
//  ClaudeUsageAggregator.swift
//  ClaudeIsland
//
//  Estimates Claude's current 5-hour usage. Claude exposes no official local
//  remaining quota, so we approximate (ccusage-style):
//    1. Collect (timestamp, tokens) from recent transcripts.
//    2. Group into the current 5-hour rolling block (window starts at the first
//       message, resets exactly 5h later).
//    3. Percentage = currentBlockTokens / highestBlockEverSeen ("--token-limit max").
//  The learned ceiling is persisted and self-calibrates with use; early numbers
//  are rough. Percentages are flagged isEstimate=true.
//

import Foundation

nonisolated enum ClaudeUsageAggregator {

    static let fiveHours: TimeInterval = 5 * 3600
    private static let maxKey = "claudeLearnedMaxBlockTokens"

    /// Compute the current 5-hour usage estimate. Safe to call off the main actor.
    static func compute() -> AgentUsage? {
        let now = Date()
        let samples = collectRecentSamples(now: now)

        guard let block = currentBlock(samples: samples, now: now) else {
            // No live window — usage has reset.
            return AgentUsage(
                source: .claude,
                fiveHour: WindowUsage(usedPercent: 0, resetsAt: nil, isEstimate: true, usedTokens: 0),
                weekly: nil,
                isActive: false
            )
        }

        // Self-calibrating ceiling.
        var learnedMax = UserDefaults.standard.integer(forKey: maxKey)
        if block.tokens > learnedMax {
            learnedMax = block.tokens
            UserDefaults.standard.set(learnedMax, forKey: maxKey)
        }
        let percent = learnedMax > 0
            ? min(100.0, Double(block.tokens) / Double(learnedMax) * 100.0)
            : 0.0

        let lastActivity = samples.map(\.0).max() ?? .distantPast
        let isActive = now.timeIntervalSince(lastActivity) < 90

        return AgentUsage(
            source: .claude,
            fiveHour: WindowUsage(
                usedPercent: percent,
                resetsAt: block.start.addingTimeInterval(fiveHours),
                isEstimate: true,
                usedTokens: block.tokens
            ),
            weekly: nil,
            isActive: isActive
        )
    }

    // MARK: - Pure block math (unit-testable)

    /// Returns the current rolling block (start + token total), or nil if the
    /// latest block's window has already elapsed. `samples` need not be sorted.
    static func currentBlock(samples: [(Date, Int)], now: Date) -> (start: Date, tokens: Int)? {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted { $0.0 < $1.0 }

        var blockStart = sorted[0].0
        var blockTokens = 0
        for (ts, tokens) in sorted {
            if ts.timeIntervalSince(blockStart) > fiveHours {
                blockStart = ts          // gap or 5h exceeded → new block
                blockTokens = 0
            }
            blockTokens += tokens
        }

        // Latest window already over → reset.
        if now.timeIntervalSince(blockStart) >= fiveHours {
            return nil
        }
        return (blockStart, blockTokens)
    }

    // MARK: - Transcript scanning

    private static func collectRecentSamples(now: Date) -> [(Date, Int)] {
        let fm = FileManager.default
        let projects = ClaudePaths.projectsDir
        guard fm.fileExists(atPath: projects.path),
              let enumerator = fm.enumerator(
                at: projects,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else { return [] }

        // Any message inside the live window lives in a file modified after
        // (now - 5.5h), so this cutoff never drops a relevant file.
        let fileCutoff = now.addingTimeInterval(-(fiveHours + 1800))
        let sampleCutoff = now.addingTimeInterval(-(fiveHours + 1800))

        var samples: [(Date, Int)] = []
        for case let url as URL in enumerator {
            guard url.pathExtension == "jsonl",
                  !url.lastPathComponent.hasPrefix("agent-") else { continue }
            let modDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            guard modDate > fileCutoff else { continue }
            parseFile(url, sampleCutoff: sampleCutoff, into: &samples)
        }
        return samples
    }

    private static func parseFile(_ url: URL, sampleCutoff: Date, into samples: inout [(Date, Int)]) {
        guard let data = FileManager.default.contents(atPath: url.path) else { return }
        let content = String(decoding: data, as: UTF8.self)

        for line in content.split(separator: "\n", omittingEmptySubsequences: true) {
            guard line.contains("\"usage\""), line.contains("\"assistant\"") else { continue }
            guard let lineData = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  json["type"] as? String == "assistant",
                  let message = json["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any] else { continue }

            guard let tsString = json["timestamp"] as? String,
                  let ts = parseDate(tsString),
                  ts > sampleCutoff else { continue }

            // input + output + cache_creation. cache_read is excluded: it's the
            // cheap cache-hit path, dwarfs everything else when summed, and barely
            // counts toward the limit — including it makes the ceiling meaningless.
            let tokens = (usage["input_tokens"] as? Int ?? 0)
                + (usage["output_tokens"] as? Int ?? 0)
                + (usage["cache_creation_input_tokens"] as? Int ?? 0)
            if tokens > 0 {
                samples.append((ts, tokens))
            }
        }
    }

    private static let isoWithFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static func parseDate(_ s: String) -> Date? {
        isoWithFraction.date(from: s) ?? isoPlain.date(from: s)
    }

    // MARK: - Self-check

    #if DEBUG
    /// Minimal runnable check of the block math. Call once at startup in DEBUG.
    static func selfCheck() {
        let base = Date(timeIntervalSince1970: 1_780_000_000)
        // Two activities 1h apart, both within window → one block, summed.
        let near = [(base, 100), (base.addingTimeInterval(3600), 50)]
        let nowNear = base.addingTimeInterval(3600 + 60)
        let block = currentBlock(samples: near, now: nowNear)
        assert(block?.tokens == 150, "expected 150, got \(String(describing: block?.tokens))")
        assert(block?.start == base, "block should start at first message")

        // A >5h gap splits blocks; the later one is current.
        let split = [(base, 999), (base.addingTimeInterval(6 * 3600), 42)]
        let nowSplit = base.addingTimeInterval(6 * 3600 + 60)
        let block2 = currentBlock(samples: split, now: nowSplit)
        assert(block2?.tokens == 42, "expected later block 42, got \(String(describing: block2?.tokens))")

        // Window fully elapsed → nil (reset).
        let old = [(base, 500)]
        let nowOld = base.addingTimeInterval(fiveHours + 120)
        assert(currentBlock(samples: old, now: nowOld) == nil, "elapsed window should reset to nil")
    }
    #endif
}

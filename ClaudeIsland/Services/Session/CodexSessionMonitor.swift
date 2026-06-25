//
//  CodexSessionMonitor.swift
//  ClaudeIsland
//
//  Surfaces Codex CLI sessions in the notch, alongside Claude sessions.
//  Codex has no hook→socket channel, so we scan ~/.codex/sessions for recently
//  active rollout files and read each one's session_meta + latest status event.
//  Read-only: produces SessionState(source: .codex) consumed directly by the
//  UI (NOT routed through SessionStore, which is Claude-specific).
//

import Combine
import Foundation

@MainActor
final class CodexSessionMonitor: ObservableObject {
    static let shared = CodexSessionMonitor()

    @Published private(set) var instances: [SessionState] = []

    /// Session state should feel live, so poll a bit faster than usage.
    private let interval: TimeInterval = 5
    private var timer: Timer?
    private var isRefreshing = false

    private init() {}

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard AppSettings.trackCodex else {
            if !instances.isEmpty { instances = [] }
            return
        }
        guard !isRefreshing else { return }
        isRefreshing = true

        Task.detached(priority: .utility) {
            let sessions = CodexSessionScanner.scanActiveSessions()
            await MainActor.run {
                self.instances = sessions
                self.isRefreshing = false
            }
        }
    }
}

// MARK: - Scanner

nonisolated enum CodexSessionScanner {
    /// A rollout untouched for longer than this is considered no longer active.
    static let activeWindow: TimeInterval = 30 * 60
    /// Cap how many sessions we surface, newest first.
    static let maxSessions = 10

    static func scanActiveSessions() -> [SessionState] {
        guard CodexPaths.isInstalled else { return [] }
        let fm = FileManager.default
        let dir = CodexPaths.sessionsDir
        guard fm.fileExists(atPath: dir.path),
              let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else { return [] }

        let cutoff = Date().addingTimeInterval(-activeWindow)
        var recent: [(URL, Date)] = []
        for case let url as URL in enumerator {
            guard url.pathExtension == "jsonl",
                  url.lastPathComponent.hasPrefix("rollout-") else { continue }
            let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            if mod > cutoff { recent.append((url, mod)) }
        }
        recent.sort { $0.1 > $1.1 }
        return recent.prefix(maxSessions).compactMap { parseSession(url: $0.0, mtime: $0.1) }
    }

    private static func parseSession(url: URL, mtime: Date) -> SessionState? {
        guard let handle = FileHandle(forReadingAtPath: url.path) else { return nil }
        defer { try? handle.close() }

        // Head: session_meta (id / cwd / model)
        let headData = handle.readData(ofLength: 16384)
        // Tail: latest status + token_count
        let size = (try? handle.seekToEnd()) ?? 0
        let tailLen = UInt64(min(Int(size), 65536))
        if size > tailLen { try? handle.seek(toOffset: size - tailLen) } else { try? handle.seek(toOffset: 0) }
        let tailData = (try? handle.readToEnd()) ?? Data()

        var sessionId = url.deletingPathExtension().lastPathComponent
        var cwd = ""
        var model = ""
        // String(decoding:as:) never fails — incomplete UTF-8 at the fixed-size
        // read boundary becomes U+FFFD instead of nilling the whole buffer.
        let head = String(decoding: headData, as: UTF8.self)
        for line in head.components(separatedBy: "\n") where line.contains("session_meta") {
            if let payload = jsonPayload(line) {
                sessionId = payload["id"] as? String ?? sessionId
                cwd = payload["cwd"] as? String ?? cwd
                model = payload["model"] as? String ?? model
            }
            break
        }

        var phase: SessionPhase = .idle
        var totalTokens = 0
        let tail = String(decoding: tailData, as: UTF8.self)
        let lines = tail.components(separatedBy: "\n").filter { !$0.isEmpty }
        for line in lines.reversed() where line.contains("token_count") {
            if let payload = jsonPayload(line),
               let info = payload["info"] as? [String: Any],
               let total = info["total_token_usage"] as? [String: Any],
               let t = intValue(total["total_tokens"]) {
                totalTokens = t
                break
            }
        }
        phase = latestPhase(lines: lines, mtime: mtime)

        let displayCwd = cwd.isEmpty ? "Codex" : cwd
        let info = ConversationInfo(
            summary: nil,
            lastMessage: model.isEmpty ? nil : model,
            lastMessageRole: nil,
            lastToolName: nil,
            firstUserMessage: nil,
            lastUserMessageDate: mtime,
            usage: UsageInfo(inputTokens: totalTokens)
        )

        return SessionState(
            sessionId: sessionId,
            cwd: displayCwd,
            source: .codex,
            phase: phase,
            conversationInfo: info,
            lastActivity: mtime
        )
    }

    /// Map Codex's last task event to a SessionPhase.
    private static func latestPhase(lines: [String], mtime: Date) -> SessionPhase {
        let recentlyActive = Date().timeIntervalSince(mtime) < 60
        for line in lines.reversed() {
            if line.contains("\"task_started\"") {
                return .processing
            }
            if line.contains("\"task_complete\"") || line.contains("turn_aborted") {
                return recentlyActive ? .waitingForInput : .idle
            }
        }
        return recentlyActive ? .waitingForInput : .idle
    }

    private static func jsonPayload(_ line: String) -> [String: Any]? {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return json["payload"] as? [String: Any]
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        if let n = value as? NSNumber { return n.intValue }
        return nil
    }
}

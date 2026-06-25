//
//  UsageSampler.swift
//  ClaudeIsland
//
//  Periodically samples Claude + Codex 5-hour usage and publishes a snapshot
//  for the notch UI. Independent of the hook/session pipeline so usage shows
//  even when no session is active.
//

import Combine
import Foundation

@MainActor
final class UsageSampler: ObservableObject {
    static let shared = UsageSampler()

    @Published private(set) var snapshot = UsageSnapshot()

    /// 5h windows move in minutes — 20s polling is plenty "real time".
    private let interval: TimeInterval = 20
    private var timer: Timer?
    private var isRefreshing = false

    private init() {}

    func start() {
        guard timer == nil else { return }
        #if DEBUG
        ClaudeUsageAggregator.selfCheck()
        #endif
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
        guard AppSettings.showUsageDisplay else {
            if snapshot != UsageSnapshot() { snapshot = UsageSnapshot() }
            return
        }
        guard !isRefreshing else { return }
        isRefreshing = true

        let trackCodex = AppSettings.trackCodex
        Task.detached(priority: .utility) {
            // Prefer Claude's OFFICIAL figures (statusLine hook); fall back to
            // the local estimate only when no official data exists yet.
            let claude = ClaudeOfficialUsageReader.read() ?? ClaudeUsageAggregator.compute()
            let codex = trackCodex ? CodexUsageReader.read() : nil
            await MainActor.run {
                self.snapshot = UsageSnapshot(claude: claude, codex: codex, updatedAt: Date())
                self.isRefreshing = false
            }
        }
    }
}

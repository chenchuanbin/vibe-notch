//
//  MenuBarController.swift
//  ClaudeIsland
//
//  Optional menu-bar (NSStatusItem) usage readout, mirroring the notch usage.
//  Title shows remaining % per agent; clicking opens a detail menu. Driven by
//  UsageSampler; toggled via AppSettings.showMenuBarUsage.
//

import AppKit
import Combine

@MainActor
final class MenuBarController {
    static var shared: MenuBarController?

    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()

    init() {
        MenuBarController.shared = self
        // Menu bar can drive usage on its own even if the notch view never appears.
        UsageSampler.shared.start()

        UsageSampler.shared.$snapshot
            .receive(on: DispatchQueue.main)
            .sink { [weak self] snapshot in
                self?.update(with: snapshot)
            }
            .store(in: &cancellables)

        applyVisibility()
    }

    /// Show or hide the status item per the current setting.
    func applyVisibility() {
        if AppSettings.showMenuBarUsage {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
                statusItem = item
            }
            update(with: UsageSampler.shared.snapshot)
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    // MARK: - Rendering

    private func update(with snapshot: UsageSnapshot) {
        guard let button = statusItem?.button else { return }

        // Icon-only: a gauge reflecting the most-constrained window. Detail in menu.
        var remainings: [Double] = []
        if let five = snapshot.claude?.fiveHour { remainings.append(five.remainingPercent) }
        if let five = snapshot.codex?.fiveHour { remainings.append(five.remainingPercent) }

        let minRemaining = remainings.min()
        button.title = ""
        let image = Self.gaugeImage(remaining: minRemaining ?? 100)
        image?.isTemplate = true
        button.image = image
        // Tint red when something is nearly exhausted, otherwise adaptive.
        button.contentTintColor = (minRemaining ?? 100) <= 15 ? .systemRed : nil

        statusItem?.menu = buildMenu(snapshot)
    }

    /// Gauge SF Symbol whose fill reflects remaining %, with name fallbacks so it
    /// renders across SF Symbols versions.
    private static func gaugeImage(remaining: Double) -> NSImage? {
        let candidates: [String]
        switch remaining {
        case ..<25:
            candidates = ["gauge.with.dots.needle.bottom.0percent", "gauge.low", "gauge.medium", "gauge"]
        case ..<60:
            candidates = ["gauge.with.dots.needle.bottom.50percent", "gauge.medium", "gauge"]
        default:
            candidates = ["gauge.with.dots.needle.bottom.100percent", "gauge.high", "gauge.medium", "gauge"]
        }
        let config = NSImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        for name in candidates {
            if let img = NSImage(systemSymbolName: name, accessibilityDescription: "Usage") {
                return img.withSymbolConfiguration(config) ?? img
            }
        }
        return nil
    }

    private func buildMenu(_ snapshot: UsageSnapshot) -> NSMenu {
        let menu = NSMenu()
        appendAgent(menu, title: "Claude", usage: snapshot.claude)
        appendAgent(menu, title: "Codex", usage: snapshot.codex)
        if menu.items.isEmpty {
            let none = NSMenuItem(title: "No usage data yet", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(title: "Quit Vibe Notch",
                       action: #selector(NSApplication.terminate(_:)),
                       keyEquivalent: "q")
        )
        return menu
    }

    private func appendAgent(_ menu: NSMenu, title: String, usage: AgentUsage?) {
        guard let usage else { return }
        if let five = usage.fiveHour {
            menu.addItem(infoItem("\(title) · 5h", five))
        }
        if let weekly = usage.weekly {
            menu.addItem(infoItem("\(title) · 7d", weekly))
        }
    }

    private func infoItem(_ label: String, _ window: WindowUsage) -> NSMenuItem {
        let estimate = window.isEstimate ? " (est)" : ""
        var text = "\(label):  \(remaining(window)) left\(estimate)"
        if let resets = window.resetsAt {
            text += "  ·  resets \(resetText(resets))"
        }
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    // MARK: - Formatting

    private func remaining(_ window: WindowUsage) -> String {
        let prefix = window.isEstimate ? "~" : ""
        return "\(prefix)\(Int(window.remainingPercent.rounded()))%"
    }

    private func resetText(_ date: Date) -> String {
        let secs = Int(date.timeIntervalSinceNow)
        if secs <= 0 { return "now" }
        let hours = secs / 3600
        let mins = (secs % 3600) / 60
        if hours >= 24 { return "\(hours / 24)d" }
        if hours > 0 { return "\(hours)h\(mins)m" }
        return "\(mins)m"
    }
}

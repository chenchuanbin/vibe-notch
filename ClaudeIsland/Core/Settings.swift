//
//  Settings.swift
//  ClaudeIsland
//
//  App settings manager using UserDefaults
//

import Foundation

/// Available notification sounds
enum NotificationSound: String, CaseIterable {
    case none = "None"
    case pop = "Pop"
    case ping = "Ping"
    case tink = "Tink"
    case glass = "Glass"
    case blow = "Blow"
    case bottle = "Bottle"
    case frog = "Frog"
    case funk = "Funk"
    case hero = "Hero"
    case morse = "Morse"
    case purr = "Purr"
    case sosumi = "Sosumi"
    case submarine = "Submarine"
    case basso = "Basso"

    /// The system sound name to use with NSSound, or nil for no sound
    var soundName: String? {
        self == .none ? nil : rawValue
    }
}

enum AppSettings {
    private static let defaults = UserDefaults.standard

    // MARK: - Keys

    private enum Keys {
        static let notificationSound = "notificationSound"
        static let claudeDirectoryName = "claudeDirectoryName"
        static let showUsageDisplay = "showUsageDisplay"
        static let trackCodex = "trackCodex"
        static let showMenuBarUsage = "showMenuBarUsage"
    }

    // MARK: - Usage Display

    /// Show the 5-hour usage badges in the notch. Defaults to on.
    static var showUsageDisplay: Bool {
        get { defaults.object(forKey: Keys.showUsageDisplay) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.showUsageDisplay) }
    }

    /// Track Codex usage/status in addition to Claude. Defaults to on.
    static var trackCodex: Bool {
        get { defaults.object(forKey: Keys.trackCodex) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.trackCodex) }
    }

    /// Show the usage readout in the macOS menu bar. Defaults to on.
    static var showMenuBarUsage: Bool {
        get { defaults.object(forKey: Keys.showMenuBarUsage) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.showMenuBarUsage) }
    }

    // MARK: - Notification Sound

    /// The sound to play when Claude finishes and is ready for input
    static var notificationSound: NotificationSound {
        get {
            guard let rawValue = defaults.string(forKey: Keys.notificationSound),
                  let sound = NotificationSound(rawValue: rawValue) else {
                return .pop // Default to Pop
            }
            return sound
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.notificationSound)
        }
    }

    // MARK: - Claude Directory

    /// The name of the Claude config directory under the user's home folder.
    /// Defaults to ".claude" (standard Claude Code installation).
    /// Change to ".claude-internal" (or similar) for enterprise/custom distributions.
    static var claudeDirectoryName: String {
        get {
            let value = defaults.string(forKey: Keys.claudeDirectoryName) ?? ""
            return value.isEmpty ? ".claude" : value
        }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespaces), forKey: Keys.claudeDirectoryName)
        }
    }
}

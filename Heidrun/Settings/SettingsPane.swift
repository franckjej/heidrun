import CommonTools
import SwiftUI

/// What a tile colour says about a setting.
enum SettingsTint {
    /// Look and behaviour.
    case behaviour
    case network
    /// Security and developer tools.
    case sensitive

    var color: Color {
        switch self {
        case .behaviour:
            return .teal
        case .network:
            // System blue is too dim on the charcoal tile in light mode.
            return Color(light: Color(red: 0.30, green: 0.65, blue: 1.0), dark: Color.blue)
        case .sensitive:
            return .orange
        }
    }
}

/// The Settings panes, in sidebar order. Raw values are persisted.
enum SettingsPane: String, CaseIterable {
    case general, identity, appearance, chatNews, notifications, sounds, privacy, connection, developer

    var title: String {
        switch self {
        case .general:
            return String(localized: "General")
        case .identity:
            return String(localized: "Identity")
        case .appearance:
            return String(localized: "Appearance")
        case .chatNews:
            return String(localized: "Chat & News")
        case .notifications:
            return String(localized: "Notifications")
        case .sounds:
            return String(localized: "Sounds")
        case .privacy:
            return String(localized: "Privacy")
        case .connection:
            return String(localized: "Connection")
        case .developer:
            return String(localized: "Developer")
        }
    }

    var summary: String {
        switch self {
        case .general:
            return String(localized: "Startup, downloads, and what happens when you close or quit.")
        case .identity:
            return String(localized: "How you appear on servers without their own bookmark settings.")
        case .appearance:
            return String(localized: "Text size and row spacing of lists, chat and news.")
        case .chatNews:
            return String(localized: "What chat shows, and how News opens.")
        case .notifications:
            return String(localized: "What Heidrun tells you about, and how it gets your attention.")
        case .sounds:
            return String(localized: "Which events play a sound.")
        case .privacy:
            return String(localized: "Who can contact you directly.")
        case .connection:
            return String(localized: "Server defaults, reconnecting, and saved passwords.")
        case .developer:
            return String(localized: "Tools for looking at the Hotline protocol.")
        }
    }

    var symbol: String {
        switch self {
        case .general:
            return "gearshape"
        case .identity:
            return "person.crop.circle"
        case .appearance:
            return "textformat.size"
        case .chatNews:
            return "bubble.left.and.bubble.right"
        case .notifications:
            return "bell"
        case .sounds:
            return "speaker.wave.2"
        case .privacy:
            return "hand.raised"
        case .connection:
            return "network"
        case .developer:
            return "hammer"
        }
    }

    var tint: SettingsTint {
        switch self {
        case .general, .identity, .appearance, .chatNews, .notifications, .sounds:
            return .behaviour
        case .connection:
            return .network
        case .privacy, .developer:
            return .sensitive
        }
    }
}

import Foundation

/// Single source of truth for `@AppStorage` keys. Constants here prevent
/// typo drift between writer and reader.
enum AppStorageKeys {
    static let defaultNickname = "Heidrun.defaultNickname"
    static let defaultIconID = "Heidrun.defaultIconID"
    /// UTF-8 emoji (empty == none).
    static let defaultEmoji = "Heidrun.defaultEmoji"
    /// Local-only user-list banner stripe id (0 = none).
    static let defaultBannerID = "Heidrun.defaultBannerID"
    static let defaultPort = "Heidrun.defaultPort"
    static let downloadFolderBookmark = "Heidrun.downloadFolderBookmark"
    static let rememberRecents = "Heidrun.rememberRecents"

    /// Italic time-of-day before each chat line. Off by default.
    static let showChatTimestamps = "Heidrun.showChatTimestamps"

    /// "Erika entered" / "Erika left" system lines. On by default.
    static let showChatJoinLeave = "Heidrun.showChatJoinLeave"

    /// In-memory recall of recently-sent chat messages (↑ in the input +
    /// the recent-messages menu). On by default; clears on disconnect.
    static let chatInputHistoryEnabled = "Heidrun.chatInputHistoryEnabled"

    /// Fetch board + threaded news on first News open (1.5+ servers).
    /// Default on. Mirrored as `NewsDefaultSurface.autoDownloadStorageKey`.
    static let newsAutoDownloadBoth = "Heidrun.newsAutoDownloadBoth"

    /// `NewsDefaultSurface` raw value. Default `automatic`.
    static let newsDefaultSurface = "Heidrun.newsDefaultSurface"

    /// When off, an unexpected disconnect goes to `.failed` (unless a
    /// matching bookmark has `autoReconnect == .alwaysOn`). Default off.
    static let autoReconnectEnabled = "Heidrun.autoReconnectEnabled"

    /// Clamped 1...20. Default 3.
    static let autoReconnectMaxAttempts = "Heidrun.autoReconnectMaxAttempts"

    /// Clamped 1...120. Default 5.
    static let autoReconnectDelaySeconds = "Heidrun.autoReconnectDelaySeconds"

    /// Master toggle. Authorization is requested lazily on first post —
    /// flipping this on does NOT prompt by itself. Default on.
    static let notificationsEnabled = "Heidrun.notificationsEnabled"

    /// Per-event toggles. All default to `true`.
    static let notifyConnected = "Heidrun.notifyConnected"
    static let notifyDisconnected = "Heidrun.notifyDisconnected"
    static let notifyPrivateMessage = "Heidrun.notifyPrivateMessage"
    static let notifyChatInvite = "Heidrun.notifyChatInvite"
    static let notifyTransferFinished = "Heidrun.notifyTransferFinished"
    static let notifyNewsPosted = "Heidrun.notifyNewsPosted"
    static let notifyBroadcast = "Heidrun.notifyBroadcast"

    /// Bounce the Dock on new activity the user can't see. Default on.
    static let dockBounceOnPrivateMessage = "Heidrun.dockBounceOnPrivateMessage"

    /// Cross-server unread total on the Dock icon. Default on.
    static let dockBadgeForUnreadMessages = "Heidrun.dockBadgeForUnreadMessages"

    /// Unread count capsules on host-sidebar rows. Default on.
    static let sidebarBadges = "Heidrun.sidebarBadges"

    /// Brief window-title pulse on new activity. Default on.
    static let flashWindowTitle = "Heidrun.flashWindowTitle"

    /// JSON `[TrackerHost]`. Default-seeded with `hltracker.com:5498`.
    static let trackerHosts = "Heidrun.trackerHosts"

    /// Hidden power-user override:
    /// `defaults write org.tastybytes.heidrun Heidrun.trackerTimeoutSeconds <seconds>`.
    /// Absent or ≤ 0 → `TrackerTimeoutDefaults.fallbackSeconds` (20).
    static let trackerTimeoutSeconds = "Heidrun.trackerTimeoutSeconds"

    /// Snapshot live connections at quit, reopen them next launch.
    /// Default on.
    static let reopenConnectionsOnLaunch = "Heidrun.reopenConnectionsOnLaunch"

    /// JSON `[ConnectionSettings]` snapshot for `SessionRestorationStore`.
    /// Not exposed in Settings — managed by the app delegate.
    static let sessionRestoration = "Heidrun.sessionRestoration"

    /// Bind saved passwords to a `.userPresence` keychain ACL. In-memory
    /// session cache means each `(server, login)` only prompts once per
    /// app launch. Defaults to `false` so the headless test bundle (which
    /// uses this app target as host) doesn't bind saves to a UI prompt.
    static let useBiometricPasswordProtection = "Heidrun.useBiometricPasswordProtection"

    /// Confirm before any action that would drop a live connection (close
    /// window, Cmd+Q). Default on. Read via `AppDataEnvironment.defaults`
    /// so isolated runs honor their own suite.
    static let confirmBeforeDisconnect = "Heidrun.confirmBeforeDisconnect"

    /// Seconds before an unanswered quit prompt quits anyway; 0 = never.
    /// Default `DisconnectConfirmation.defaultQuitAutoConfirmSeconds`.
    static let quitAutoConfirmSeconds = "Heidrun.quitAutoConfirmSeconds"

    /// Skip the quit prompt on system logout / restart / shutdown. Default on.
    static let skipQuitConfirmOnSessionEnd = "Heidrun.skipQuitConfirmOnSessionEnd"

    /// Developer toggle: new connections attach a `PacketObserver` that
    /// funnels every wire transaction into `ProtocolConsoleStore`. Off by
    /// default — pure overhead when not debugging dialects.
    static let enableProtocolConsole = "Heidrun.enableProtocolConsole"

    /// `ContentSize.Preset` rawValue. Default `standard`. Mirrored as a
    /// literal in `HeidrunUI.ContentSizeReader.storageKey` so HeidrunUI
    /// doesn't have to import the app target.
    static let contentSize = "Heidrun.contentSize"

    /// Resume dropped downloads automatically. Opt-in: default off.
    static let retryFailedDownloads = "Heidrun.retryFailedDownloads"

    /// Ping the server every 30 s so it doesn't drop an idle connection.
    /// Default on. Applies to new connections.
    static let sendKeepalive = "Heidrun.sendKeepalive"

    /// Drop private messages, except from people the user has written to.
    /// Default off.
    static let refusePrivateMessages = "Heidrun.refusePrivateMessages"

    /// Answer refused messages with `autoReplyText`. Default off.
    static let autoReplyEnabled = "Heidrun.autoReplyEnabled"
    static let autoReplyText = "Heidrun.autoReplyText"

    /// Drop private chat invitations. Default off.
    static let refuseChatInvitations = "Heidrun.refuseChatInvitations"

    /// `SettingsPane` raw value the Settings window reopens on.
    static let settingsSelectedPane = "Heidrun.settingsSelectedPane"
}

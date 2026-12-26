import AppKit
import CommonTools
import SwiftUI
import UserNotifications

struct NotificationsSettingsPane: View {
    @AppStorage(AppStorageKeys.notificationsEnabled) private var notificationsEnabled: Bool = true
    @AppStorage(AppStorageKeys.notifyConnected) private var notifyConnected: Bool = true
    @AppStorage(AppStorageKeys.notifyDisconnected) private var notifyDisconnected: Bool = true
    @AppStorage(AppStorageKeys.notifyPrivateMessage) private var notifyPrivateMessage: Bool = true
    @AppStorage(AppStorageKeys.notifyBroadcast) private var notifyBroadcast: Bool = true
    @AppStorage(AppStorageKeys.notifyChatInvite) private var notifyChatInvite: Bool = true
    @AppStorage(AppStorageKeys.notifyTransferFinished) private var notifyTransferFinished: Bool = true
    @AppStorage(AppStorageKeys.notifyNewsPosted) private var notifyNewsPosted: Bool = true
    @AppStorage(AppStorageKeys.dockBounceOnPrivateMessage) private var dockBounceOnPrivateMessage: Bool = true
    @AppStorage(AppStorageKeys.dockBadgeForUnreadMessages) private var dockBadgeForUnreadMessages: Bool = true
    @AppStorage(AppStorageKeys.sidebarBadges) private var sidebarBadges: Bool = true
    @AppStorage(AppStorageKeys.flashWindowTitle) private var flashWindowTitle: Bool = true

    @State private var authorization: UNAuthorizationStatus = .notDetermined

    var body: some View {
        Form {
            SettingsPaneHeader(pane: .notifications)
            Section("System notifications") {
                Toggle(isOn: $notificationsEnabled) {
                    SettingsRowLabel("Show system notifications", symbol: "bell")
                }
                authorizationRow
            }
            Section("Notify me about") {
                toggleRow("Connected to server", symbol: "bolt", isOn: $notifyConnected)
                toggleRow("Disconnected from server", symbol: "bolt.slash", isOn: $notifyDisconnected)
                toggleRow("Private message", symbol: "envelope", isOn: $notifyPrivateMessage)
                toggleRow("Server broadcast", symbol: "megaphone", isOn: $notifyBroadcast)
                toggleRow("Private chat invitation", symbol: "bubble.left.and.bubble.right", isOn: $notifyChatInvite)
                toggleRow("Download or upload finished", symbol: "arrow.up.arrow.down", isOn: $notifyTransferFinished)
                toggleRow("News posted", symbol: "newspaper", isOn: $notifyNewsPosted)
            }
            .disabled(!notificationsEnabled)
            Section("Attention") {
                toggleRow("Bounce the Dock icon on new activity", symbol: "dock.rectangle", isOn: $dockBounceOnPrivateMessage)
                toggleRow("Show unread count on the Dock icon", symbol: "app.badge", isOn: $dockBadgeForUnreadMessages)
                toggleRow("Show unread badges in the sidebar", symbol: "sidebar.left", isOn: $sidebarBadges)
                toggleRow("Flash the window title on new activity", symbol: "macwindow", isOn: $flashWindowTitle)
            }
        }
        .task { await refreshAuthorization() }
        // The window outlives a trip to System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refreshAuthorization() }
        }
    }

    private func toggleRow(_ title: LocalizedStringKey, symbol: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { SettingsRowLabel(title, symbol: symbol) }
    }

    @ViewBuilder
    private var authorizationRow: some View {
        switch authorization {
        case .denied:
            LabeledContent {
                Button("Open System Settings") { openNotificationSettings() }
            } label: {
                SettingsRowLabel(
                    "Blocked by macOS",
                    caption: "Heidrun stays silent until you allow notifications in System Settings.",
                    symbol: "bell.slash",
                    tint: .sensitive
                )
            }
        case .notDetermined:
            Text("macOS will ask for permission the first time a notification needs to fire.")
                .font(.caption)
                .foregroundStyle(.secondary)
        default:
            EmptyView()
        }
    }

    private func refreshAuthorization() async {
        authorization = await NotificationCenterService.shared.authorizationStatusForDisplay()
    }

    private func openNotificationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") else { return }
        NSWorkspace.shared.open(url)
    }
}

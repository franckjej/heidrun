import HeidrunNews
import SwiftUI

struct ChatNewsSettingsPane: View {
    @AppStorage(AppStorageKeys.showChatTimestamps) private var showChatTimestamps: Bool = false
    @AppStorage(AppStorageKeys.showChatJoinLeave) private var showChatJoinLeave: Bool = true
    @AppStorage(AppStorageKeys.chatInputHistoryEnabled) private var chatInputHistoryEnabled: Bool = true
    @AppStorage(AppStorageKeys.newsAutoDownloadBoth) private var newsAutoDownloadBoth: Bool = true
    @AppStorage(AppStorageKeys.newsDefaultSurface) private var newsDefaultSurface: NewsDefaultSurface = .automatic

    var body: some View {
        Form {
            SettingsPaneHeader(pane: .chatNews)
            Section("Chat") {
                Toggle(isOn: $showChatTimestamps) {
                    SettingsRowLabel("Show timestamps before each message", symbol: "clock")
                }
                Toggle(isOn: $showChatJoinLeave) {
                    SettingsRowLabel(
                        "Show join / leave notifications",
                        caption: "Adds a system line in public chat when someone connects or disconnects.",
                        symbol: "person.2"
                    )
                }
                Toggle(isOn: $chatInputHistoryEnabled) {
                    SettingsRowLabel(
                        "Remember recently sent messages",
                        caption: "Press \u{2191} in the chat input to recall them. Cleared when you disconnect.",
                        symbol: "clock.arrow.circlepath"
                    )
                }
            }
            Section("News") {
                Toggle(isOn: $newsAutoDownloadBoth) {
                    SettingsRowLabel(
                        "Download board and threaded news automatically",
                        caption: "Fetches both when you first open News on a server that has threaded news.",
                        symbol: "arrow.down.circle"
                    )
                }
                Picker(selection: $newsDefaultSurface) {
                    Text("Automatic").tag(NewsDefaultSurface.automatic)
                    Text("Threaded").tag(NewsDefaultSurface.threaded)
                    Text("Board").tag(NewsDefaultSurface.board)
                } label: {
                    SettingsRowLabel(
                        "Default news view",
                        caption: "Automatic opens threaded news, or the board when threaded news is empty.",
                        symbol: "newspaper"
                    )
                }
            }
        }
    }
}

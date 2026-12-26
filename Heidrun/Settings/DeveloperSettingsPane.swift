import SwiftUI

struct DeveloperSettingsPane: View {
    @AppStorage(AppStorageKeys.enableProtocolConsole) private var enableProtocolConsole: Bool = false

    var body: some View {
        Form {
            SettingsPaneHeader(pane: .developer)
            Section {
                Toggle(isOn: $enableProtocolConsole) {
                    SettingsRowLabel(
                        "Enable protocol console",
                        caption: "Window → Protocol Console lists every Hotline transaction and marks unknown ones red. Applies to new connections.",
                        symbol: "terminal",
                        tint: .sensitive
                    )
                }
            }
        }
    }
}

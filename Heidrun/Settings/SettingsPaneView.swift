import HeidrunUI
import SwiftUI

/// The pane beside the sidebar. Each pane is a grouped form that scrolls itself.
struct SettingsPaneView: View {
    let navigation: SettingsNavigation

    var body: some View {
        pane
            .formStyle(.grouped)
            .toggleStyle(.switch)
            .softTopScrollEdge()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .heidrunContentSizeFromStorage()
            .defaultAppStorage(AppDataEnvironment.defaults)
    }

    @ViewBuilder
    private var pane: some View {
        switch navigation.selection {
        case .general:
            GeneralSettingsPane()
        case .identity:
            IdentitySettingsPane()
        case .appearance:
            AppearanceSettingsPane()
        case .chatNews:
            ChatNewsSettingsPane()
        case .notifications:
            NotificationsSettingsPane()
        case .sounds:
            SoundsSettingsPane()
        case .privacy:
            PrivacySettingsPane()
        case .connection:
            ConnectionSettingsPane()
        case .developer:
            DeveloperSettingsPane()
        }
    }
}

private extension View {
    /// Rows blur under the title bar, as in System Settings.
    @ViewBuilder
    func softTopScrollEdge() -> some View {
        if #available(macOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
    }
}

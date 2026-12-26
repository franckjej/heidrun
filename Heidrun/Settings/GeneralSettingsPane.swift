import AppKit
import CommonTools
import HeidrunFiles
import SwiftUI

struct GeneralSettingsPane: View {
    @AppStorage(AppStorageKeys.reopenConnectionsOnLaunch) private var reopenConnectionsOnLaunch: Bool = true
    @AppStorage(AppStorageKeys.rememberRecents) private var rememberRecents: Bool = true
    @AppStorage(AppStorageKeys.retryFailedDownloads) private var retryFailedDownloads: Bool = false
    @AppStorage(AppStorageKeys.confirmBeforeDisconnect) private var confirmBeforeDisconnect: Bool = true
    @AppStorage(AppStorageKeys.quitAutoConfirmSeconds)
    private var quitAutoConfirmSeconds: Int = DisconnectConfirmation.defaultQuitAutoConfirmSeconds
    @AppStorage(AppStorageKeys.skipQuitConfirmOnSessionEnd) private var skipQuitConfirmOnSessionEnd: Bool = true

    @State private var downloadFolderPath = Self.currentDownloadFolderPath()
    @State private var showingClearConfirm = false

    var body: some View {
        Form {
            SettingsPaneHeader(pane: .general)
            startupSection
            downloadsSection
            closingSection
        }
        .confirmationDialog(
            "Clear stored recent servers?",
            isPresented: $showingClearConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) { RecentsRegistry.shared.clear() }
            Button("Keep", role: .cancel) { rememberRecents = true }
        }
    }

    private var startupSection: some View {
        Section("Startup") {
            Toggle(isOn: $reopenConnectionsOnLaunch) {
                SettingsRowLabel(
                    "Reopen previous connections on launch",
                    caption: "Servers you were connected to when you quit open again, one window each.",
                    symbol: "arrow.uturn.backward.circle"
                )
            }
            Toggle(isOn: $rememberRecents) {
                SettingsRowLabel("Remember recent servers", symbol: "clock")
            }
            .onChange(of: rememberRecents) { _, newValue in
                if !newValue { showingClearConfirm = true }
            }
        }
    }

    private var downloadsSection: some View {
        Section("Downloads") {
            LabeledContent {
                HStack(spacing: Spacing.xsmall.rawValue) {
                    Text(verbatim: downloadFolderPath)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .help(Text(verbatim: downloadFolderPath))
                    Button("Choose…") { pickDownloadFolder() }
                }
            } label: {
                SettingsRowLabel("Download folder", symbol: "folder")
            }
            Toggle(isOn: $retryFailedDownloads) {
                SettingsRowLabel(
                    "Retry failed downloads",
                    caption: "Resumes a dropped file up to three times. Folders aren't retried.",
                    symbol: "arrow.clockwise.circle"
                )
            }
        }
    }

    private var closingSection: some View {
        Section("Closing and quitting") {
            Toggle(isOn: $confirmBeforeDisconnect) {
                SettingsRowLabel(
                    "Warn before closing a connected window or quitting",
                    symbol: "exclamationmark.triangle"
                )
            }
            Picker(selection: $quitAutoConfirmSeconds) {
                ForEach(DisconnectConfirmation.quitAutoConfirmChoices, id: \.self) { seconds in
                    if seconds == 0 {
                        Text("Never").tag(seconds)
                    } else {
                        Text(verbatim: Duration.seconds(seconds).formatted(.units(width: .wide)))
                            .tag(seconds)
                    }
                }
            } label: {
                SettingsRowLabel(
                    "Quit automatically after",
                    caption: "An unanswered quit prompt can't hold up a restart or update.",
                    symbol: "timer"
                )
            }
            .disabled(!confirmBeforeDisconnect)
            Toggle(isOn: $skipQuitConfirmOnSessionEnd) {
                SettingsRowLabel(
                    "Don't ask when logging out, restarting or shutting down",
                    symbol: "power"
                )
            }
            .disabled(!confirmBeforeDisconnect)
        }
    }

    private static func currentDownloadFolderPath() -> String {
        FilesFeature.resolveDownloadFolder(in: AppDataEnvironment.defaults).path
    }

    private func pickDownloadFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let bookmark = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            AppDataEnvironment.defaults.set(bookmark, forKey: AppStorageKeys.downloadFolderBookmark)
            downloadFolderPath = url.path
        } catch {
            // The old pane showed the new path even though nothing was saved.
            NSAlert(error: error).runModal()
        }
    }
}

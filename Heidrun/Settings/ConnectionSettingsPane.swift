import CommonTools
import SwiftUI

struct ConnectionSettingsPane: View {
    @AppStorage(AppStorageKeys.defaultPort) private var defaultPort: Int = 5500
    @AppStorage(AppStorageKeys.sendKeepalive) private var sendKeepalive: Bool = true
    @AppStorage(AppStorageKeys.autoReconnectEnabled) private var autoReconnectEnabled: Bool = false
    @AppStorage(AppStorageKeys.autoReconnectMaxAttempts) private var autoReconnectMaxAttempts: Int = 3
    @AppStorage(AppStorageKeys.autoReconnectDelaySeconds) private var autoReconnectDelaySeconds: Int = 5
    @AppStorage(AppStorageKeys.useBiometricPasswordProtection) private var useBiometricPasswordProtection: Bool = false

    var body: some View {
        Form {
            SettingsPaneHeader(pane: .connection)
            Section("Server defaults") {
                LabeledContent {
                    HStack(spacing: Spacing.xsmall.rawValue) {
                        TextField("Default port", value: portBinding, format: .number.grouping(.never))
                            .labelsHidden()
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 64)
                        Stepper("Default port", value: portBinding, in: 1...65535)
                            .labelsHidden()
                    }
                } label: {
                    SettingsRowLabel("Default port", symbol: "number", tint: .network)
                }
                Toggle(isOn: $sendKeepalive) {
                    SettingsRowLabel(
                        "Send keep-alive pings",
                        caption: "Some servers drop quiet clients without them. Applies to new connections.",
                        symbol: "waveform.path.ecg",
                        tint: .network
                    )
                }
            }
            autoReconnectSection
            securitySection
        }
    }

    private var autoReconnectSection: some View {
        Section("Auto-reconnect") {
            Toggle(isOn: $autoReconnectEnabled) {
                SettingsRowLabel(
                    "Automatically reconnect after an unexpected disconnect",
                    caption: "Kicks and failed logins are never retried.",
                    symbol: "arrow.clockwise",
                    tint: .network
                )
            }
            Group {
                countRow("Try up to", unit: "times", symbol: "repeat", value: $autoReconnectMaxAttempts, range: 1...20)
                countRow(
                    "Wait",
                    unit: "seconds between attempts",
                    symbol: "timer",
                    value: $autoReconnectDelaySeconds,
                    range: 1...120
                )
            }
            .disabled(!autoReconnectEnabled)
        }
    }

    private var securitySection: some View {
        Section("Security") {
            Toggle(isOn: $useBiometricPasswordProtection) {
                SettingsRowLabel(
                    "Require Touch ID for saved passwords",
                    caption: KeychainPasswordStore.isBiometricAvailable
                        ? "Asked once per server each time Heidrun runs."
                        : "This Mac has no Touch ID or paired Apple Watch.",
                    symbol: "touchid",
                    tint: .sensitive
                )
            }
            .disabled(!KeychainPasswordStore.isBiometricAvailable)
            .onChange(of: useBiometricPasswordProtection, initial: true) { _, newValue in
                // Re-assert on mount in case another module wrote the flag
                // after `HeidrunMainApp.init` set it.
                KeychainPasswordStore.useBiometricACL = newValue
            }
        }
    }

    private func countRow(
        _ title: LocalizedStringKey,
        unit: LocalizedStringKey,
        symbol: String,
        value: Binding<Int>,
        range: ClosedRange<Int>
    ) -> some View {
        LabeledContent {
            HStack(spacing: Spacing.xsmall.rawValue) {
                Text(verbatim: value.wrappedValue.formatted(.number.grouping(.never)))
                    .monospacedDigit()
                Text(unit)
                    .foregroundStyle(.secondary)
                Stepper(title, value: value, in: range)
                    .labelsHidden()
            }
        } label: {
            SettingsRowLabel(title, symbol: symbol, tint: .network)
        }
    }

    /// The field accepts any number; the stored port stays valid.
    private var portBinding: Binding<Int> {
        Binding(
            get: { defaultPort },
            set: { defaultPort = min(max($0, 1), 65535) }
        )
    }
}

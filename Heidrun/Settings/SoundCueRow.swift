import CommonTools
import HeidrunUI
import SwiftUI

/// One cue in the Sounds pane: preview button plus enable switch.
struct SoundCueRow: View {
    let cue: SoundCue
    @AppStorage private var isEnabled: Bool

    init(cue: SoundCue) {
        self.cue = cue
        _isEnabled = AppStorage(wrappedValue: true, SoundPlayer.defaultsKey(for: cue))
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: Spacing.xsmall.rawValue) {
                Button("Play") { SoundPlayer.shared.preview(cue) }
                    .controlSize(.small)
                Toggle(title, isOn: $isEnabled)
                    .labelsHidden()
            }
        } label: {
            SettingsRowLabel(title, symbol: symbol)
        }
    }

    private var symbol: String {
        switch cue {
        case .login:
            "bolt"
        case .logout:
            "bolt.slash"
        case .chatPost:
            "bubble.left"
        case .doorbell:
            "bubble.left.and.bubble.right"
        case .news:
            "newspaper"
        case .serverMessage:
            "envelope"
        case .fileDone:
            "arrow.up.arrow.down"
        }
    }

    private var title: LocalizedStringKey {
        switch cue {
        case .login:
            "Connected"
        case .logout:
            "Disconnected"
        case .chatPost:
            "Chat message"
        case .doorbell:
            "Private chat invitation"
        case .news:
            "News posted"
        case .serverMessage:
            "Private message or broadcast"
        case .fileDone:
            "Transfer finished"
        }
    }
}

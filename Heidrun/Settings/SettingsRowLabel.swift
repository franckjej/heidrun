import CommonTools
import SwiftUI

/// A Settings row's label: icon tile, title, optional caption.
struct SettingsRowLabel: View {
    private let title: LocalizedStringKey
    private let caption: LocalizedStringKey?
    private let symbol: String
    private let tint: SettingsTint

    init(
        _ title: LocalizedStringKey,
        caption: LocalizedStringKey? = nil,
        symbol: String,
        tint: SettingsTint = .behaviour
    ) {
        self.title = title
        self.caption = caption
        self.symbol = symbol
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: Spacing.xsmall.rawValue) {
            SettingsIcon(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: Spacing.tiny.rawValue) {
                Text(title)
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// First section of every pane: large icon, name, one sentence.
struct SettingsPaneHeader: View {
    let pane: SettingsPane

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: Spacing.small.rawValue) {
                SettingsIcon(symbol: pane.symbol, tint: pane.tint, size: SettingsIcon.headerSize)
                VStack(alignment: .leading, spacing: Spacing.xxsmall.rawValue) {
                    Text(verbatim: pane.title)
                        .font(.title2.weight(.bold))
                    Text(verbatim: pane.summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, .xsmall)
            .accessibilityElement(children: .combine)
        }
    }
}

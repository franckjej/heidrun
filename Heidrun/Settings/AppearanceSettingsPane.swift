import CommonTools
import HeidrunUI
import SwiftUI

struct AppearanceSettingsPane: View {
    @AppStorage(AppStorageKeys.contentSize)
    private var contentSizeRawValue: String = ContentSize.default.preset.rawValue
    @AppStorage(ContentSizeReader.bodyOverrideKey(for: .compact)) private var compactBodyOverride: Double = 0
    @AppStorage(ContentSizeReader.bodyOverrideKey(for: .standard)) private var standardBodyOverride: Double = 0
    @AppStorage(ContentSizeReader.bodyOverrideKey(for: .comfortable)) private var comfortableBodyOverride: Double = 0
    // macOS "Sidebar icon size" (NSGlobalDomain). `\.sidebarRowSize` only
    // has a value inside a `.sidebar` List. `2` (medium) is the OS default.
    @AppStorage(ContentSize.DensityMode.systemSidebarSizeDefaultsKey) private var systemSizeMode: Int = 2

    var body: some View {
        Form {
            SettingsPaneHeader(pane: .appearance)
            Section {
                LabeledContent {
                    Picker("Content density", selection: densityModeBinding) {
                        ForEach(Self.choices, id: \.mode) { choice in
                            choiceRow(choice).tag(choice.mode)
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                } label: {
                    SettingsRowLabel("Content density", symbol: "textformat.size")
                }
                LabeledContent {
                    bodySizeControls
                } label: {
                    SettingsRowLabel("Body size", symbol: "textformat")
                }
            }
            Section("Preview") {
                preview
            }
        }
    }

    /// "Aa" uses the preset's default size, so rows don't move when the
    /// body size is nudged.
    private func choiceRow(_ choice: DensityChoice) -> some View {
        let preset = choice.mode.resolvedPreset(systemRowSize: systemRowSize)
        return HStack(spacing: Spacing.xsmall.rawValue) {
            Text(verbatim: "Aa")
                .font(.system(size: preset.defaultBodyPointSize))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(choice.title)
                Text(choice.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, .xxsmall)
    }

    /// Reset stays present but disabled, so a quick second click on + can't land on it.
    private var bodySizeControls: some View {
        let preset = selectedPreset
        let current = resolvedBodySize(for: preset)
        let range = ContentSize.bodyPointSizeRange
        return HStack(spacing: Spacing.xsmall.rawValue) {
            glyphButton("minus") { setBodyOverride(current - 1, for: preset) }
                .disabled(current <= range.lowerBound)
                .help("Smaller body text")
            Text(verbatim: "\(Int(current))pt")
                .monospacedDigit()
                .frame(minWidth: 32)
            glyphButton("plus") { setBodyOverride(current + 1, for: preset) }
                .disabled(current >= range.upperBound)
                .help("Larger body text")
            glyphButton("arrow.counterclockwise.circle") { setBodyOverride(0, for: preset) }
                .disabled(bodyOverride(for: preset) <= 0)
                .help("Restore the preset's built-in body size")
        }
    }

    private func glyphButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: Spacing.xxsmall.rawValue) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xsmall.rawValue) {
                Image(systemName: "bubble.left").foregroundStyle(.tint)
                Text(verbatim: "Erika: Welcome to Heidrun.")
                    .heidrunBody()
            }
            Text(verbatim: "12:34")
                .heidrunCaption()
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Values

    private var densityModeBinding: Binding<ContentSize.DensityMode> {
        Binding(
            get: { ContentSize.DensityMode(rawValue: contentSizeRawValue) ?? .standard },
            set: { contentSizeRawValue = $0.rawValue }
        )
    }

    private var systemRowSize: SidebarRowSize {
        ContentSize.DensityMode.sidebarRowSize(forSizeMode: systemSizeMode)
    }

    private var selectedPreset: ContentSize.Preset {
        densityModeBinding.wrappedValue.resolvedPreset(systemRowSize: systemRowSize)
    }

    private func resolvedBodySize(for preset: ContentSize.Preset) -> CGFloat {
        let override = bodyOverride(for: preset)
        return override > 0 ? CGFloat(override) : preset.defaultBodyPointSize
    }

    private func bodyOverride(for preset: ContentSize.Preset) -> Double {
        switch preset {
        case .compact:
            return compactBodyOverride
        case .standard:
            return standardBodyOverride
        case .comfortable:
            return comfortableBodyOverride
        }
    }

    /// 0 clears the override.
    private func setBodyOverride(_ value: CGFloat, for preset: ContentSize.Preset) {
        let range = ContentSize.bodyPointSizeRange
        let clamped = value <= 0 ? 0 : Double(min(max(value, range.lowerBound), range.upperBound))
        switch preset {
        case .compact:
            compactBodyOverride = clamped
        case .standard:
            standardBodyOverride = clamped
        case .comfortable:
            comfortableBodyOverride = clamped
        }
    }

    private struct DensityChoice {
        let mode: ContentSize.DensityMode
        let title: LocalizedStringKey
        let subtitle: LocalizedStringKey
    }

    private static let choices: [DensityChoice] = [
        DensityChoice(mode: .compact, title: "Compact", subtitle: "Smaller text, tighter rows"),
        DensityChoice(mode: .standard, title: "Standard", subtitle: "The default macOS size"),
        DensityChoice(mode: .comfortable, title: "Comfortable", subtitle: "Bigger text, roomier rows"),
        DensityChoice(mode: .system, title: "System Setting", subtitle: "Match the macOS sidebar icon size")
    ]
}

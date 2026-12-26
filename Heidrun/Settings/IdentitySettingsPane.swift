import SwiftUI

struct IdentitySettingsPane: View {
    @AppStorage(AppStorageKeys.defaultNickname) private var defaultNickname: String = NSFullUserName()
    @AppStorage(AppStorageKeys.defaultIconID) private var defaultIconID: Int = 0
    @AppStorage(AppStorageKeys.defaultEmoji) private var defaultEmoji: String = ""
    @AppStorage(AppStorageKeys.defaultBannerID) private var defaultBannerID: Int = 0

    var body: some View {
        Form {
            SettingsPaneHeader(pane: .identity)
            Section {
                LabeledContent {
                    TextField("Nickname", text: $defaultNickname)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                } label: {
                    SettingsRowLabel("Nickname", symbol: "person")
                }
                LabeledContent {
                    IconPickerButton(iconID: iconBinding)
                } label: {
                    SettingsRowLabel("Icon", symbol: "photo")
                }
                LabeledContent {
                    EmojiPickerButton(emoji: emojiBinding)
                } label: {
                    SettingsRowLabel(
                        "Emoji",
                        caption: "Shown instead of the icon on servers that support it.",
                        symbol: "face.smiling"
                    )
                }
                LabeledContent {
                    BannerPickerButton(bannerID: bannerBinding)
                } label: {
                    SettingsRowLabel(
                        "Banner",
                        caption: "Only you see it. It isn't sent to servers.",
                        symbol: "flag"
                    )
                }
            }
        }
    }

    /// Picking an icon fans the new identity to every live connection via
    /// TX 304 and clears the emoji slot.
    private var iconBinding: Binding<UInt16> {
        Binding(
            get: { UInt16(clamping: defaultIconID) },
            set: { newID in
                defaultIconID = Int(newID)
                storeEmoji("")
                ActiveConnections.shared.broadcastSelfIdentity(icon: newID, emoji: nil)
            }
        )
    }

    private var emojiBinding: Binding<String> {
        Binding(
            get: { defaultEmoji },
            set: { newEmoji in
                storeEmoji(newEmoji)
                ActiveConnections.shared.broadcastSelfIdentity(
                    icon: UInt16(clamping: defaultIconID),
                    emoji: newEmoji.isEmpty ? nil : newEmoji
                )
            }
        )
    }

    /// Local-only banner ID — never broadcast over the wire.
    private var bannerBinding: Binding<UInt16> {
        Binding(
            get: { UInt16(clamping: defaultBannerID) },
            set: { defaultBannerID = Int($0) }
        )
    }

    /// Writes the suite directly: `@AppStorage` writes were silently dropped
    /// through the popover's captured binding. The assignment repaints.
    private func storeEmoji(_ newEmoji: String) {
        AppDataEnvironment.defaults.set(newEmoji, forKey: AppStorageKeys.defaultEmoji)
        defaultEmoji = newEmoji
    }
}

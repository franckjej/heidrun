import CommonTools
import HeidrunMessages
import SwiftUI

struct PrivacySettingsPane: View {
    @AppStorage(AppStorageKeys.refusePrivateMessages) private var refusePrivateMessages: Bool = false
    @AppStorage(AppStorageKeys.autoReplyEnabled) private var autoReplyEnabled: Bool = false
    @AppStorage(AppStorageKeys.autoReplyText) private var autoReplyText: String = ""
    @AppStorage(AppStorageKeys.refuseChatInvitations) private var refuseChatInvitations: Bool = false

    private let blockList: BlockList

    init(blockList: BlockList = .shared) {
        self.blockList = blockList
    }

    var body: some View {
        Form {
            SettingsPaneHeader(pane: .privacy)
            everyoneSection
            blockedSection
        }
    }

    private var everyoneSection: some View {
        Section("Everyone") {
            Toggle(isOn: $refusePrivateMessages) {
                SettingsRowLabel(
                    "Refuse private messages",
                    caption: "People you've written to since connecting can still answer. Broadcasts always arrive.",
                    symbol: "envelope",
                    tint: .sensitive
                )
            }
            Group {
                Toggle(isOn: $autoReplyEnabled) {
                    SettingsRowLabel(
                        "Reply automatically",
                        caption: "Sent once to each person whose message is refused.",
                        symbol: "arrowshape.turn.up.left",
                        tint: .sensitive
                    )
                }
                TextField("Reply text", text: $autoReplyText, axis: .vertical)
                    .lineLimit(1...4)
                    .disabled(!autoReplyEnabled)
            }
            .disabled(!refusePrivateMessages)
            Toggle(isOn: $refuseChatInvitations) {
                SettingsRowLabel(
                    "Refuse private chat invitations",
                    symbol: "bubble.left.and.bubble.right",
                    tint: .sensitive
                )
            }
        }
    }

    private var blockedSection: some View {
        Section("Blocked people") {
            if blockList.entries.isEmpty {
                Text("Nobody is blocked. To block someone, right-click them in the user list or in Messages.")
                    .foregroundStyle(.secondary)
            }
            ForEach(blockList.entries) { entry in
                // Not `LabeledContent`: it aligns the button with the first line.
                HStack {
                    VStack(alignment: .leading, spacing: Spacing.tiny.rawValue) {
                        Text(verbatim: entry.nickname)
                        Text(verbatim: entry.serverKey)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Remove") { blockList.remove(entry.nickname, on: entry.serverKey) }
                }
            }
        }
    }
}

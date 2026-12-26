import AppKit
import Testing
@testable import HeidrunMessages

@MainActor
@Suite("Conversation context menu")
struct ConversationMenuTests {
    /// The menu for a conversation, and what choosing its items does.
    private func menu(isBlocked: Bool?, choosing index: Int) -> (separators: Int, log: [String]) {
        _ = NSApplication.shared // Sends the menu actions.
        var log: [String] = []
        let conversation = ConversationDisplay(
            id: 7,
            nickname: "Pest",
            iconID: nil,
            emoji: nil,
            isOnline: true,
            hasUnread: false,
            isBlocked: isBlocked,
            lastMessagePreview: nil
        )
        let coordinator = ConversationsTableView(
            conversations: [conversation],
            selectedID: nil,
            onSelect: { _ in },
            onDelete: { log.append("delete \($0)") },
            onSetBlocked: { log.append("block \($0) \($1)") },
            transcriptText: { _ in nil },
            transcriptTitle: { _ in "" }
        ).makeCoordinator()
        let menu = NSMenu()
        coordinator.fill(menu, for: conversation)
        withExtendedLifetime(coordinator) { menu.performActionForItem(at: index) }
        return (menu.items.count(where: \.isSeparatorItem), log)
    }

    @Test("offers Block or Unblock, then Delete")
    func items() {
        #expect(menu(isBlocked: false, choosing: 0).log == ["block true 7"])
        #expect(menu(isBlocked: true, choosing: 0).log == ["block false 7"])
        #expect(menu(isBlocked: false, choosing: 2).log == ["delete 7"])
    }

    @Test("offers only Delete for someone who can't be blocked")
    func onlyDelete() {
        let result = menu(isBlocked: nil, choosing: 0)
        #expect(result.log == ["delete 7"])
        #expect(result.separators == 0)
    }
}

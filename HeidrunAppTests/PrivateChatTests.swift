import Foundation
import Testing
@testable import Heidrun
import HeidrunChat
import HeidrunCore
import HeidrunMessages

@MainActor
@Suite("Private chat in a connection")
struct PrivateChatTests {
    private static let chat = ChatID(rawValue: 5)
    private static let friend = User(socket: 8, nickname: "Friend")
    private static let pest = User(socket: 7, nickname: "Pest")

    private func withConnection(
        _ body: @MainActor (ConnectionHandle, ConnectionHandleFakeClient, UserDefaults) async throws -> Void
    ) async throws {
        let suiteName = "PrivateChatTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let client = ConnectionHandleFakeClient(roster: [Self.pest, Self.friend])
        let handle = ConnectionHandle(
            settings: ConnectionSettings(name: "Test", address: "hl.example.com"),
            client: client,
            defaults: defaults,
            blockList: BlockList(defaults: defaults),
            playSound: { _ in }
        )
        await handle.start()
        try await body(handle, client, defaults)
        handle.cancel()
    }

    private func waitFor(_ predicate: () -> Bool) async {
        for _ in 0..<200 where !predicate() {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private func invite(from user: User, to chat: ChatID = chat) -> HotlineEvent {
        .privateChatInvited(chat: chat, fromUser: user.socket, message: nil)
    }

    @Test("blocked and refused invitations never reach the switcher")
    func filteredInvitations() async throws {
        try await withConnection { handle, client, defaults in
            handle.setBlocked(true, user: Self.pest)
            client.emit(invite(from: Self.pest, to: ChatID(rawValue: 6)))
            client.emit(invite(from: Self.friend))
            await waitFor { !handle.privateChats.invitations.isEmpty }
            #expect(handle.privateChats.invitations.map(\.nickname) == ["Friend"])

            defaults.set(true, forKey: AppStorageKeys.refuseChatInvitations)
            client.emit(invite(from: Self.friend, to: ChatID(rawValue: 9)))
            client.emit(.messageReceived(from: Self.friend.socket, message: "marker"))
            await waitFor { !handle.messagesVM.threads.isEmpty }
            try await Task.sleep(for: .milliseconds(50))
            #expect(handle.privateChats.invitations.map(\.chat) == [Self.chat])
        }
    }

    @Test("blocking someone drops their open invitation")
    func blockingDropsInvitation() async throws {
        try await withConnection { handle, client, _ in
            client.emit(invite(from: Self.pest))
            await waitFor { !handle.privateChats.invitations.isEmpty }
            handle.setBlocked(true, user: Self.pest)
            #expect(handle.privateChats.invitations.isEmpty)
        }
    }

    @Test("an unseen room line raises the Chat badge; disconnecting closes the rooms")
    func badgeAndDisconnect() async throws {
        try await withConnection { handle, client, _ in
            client.emit(invite(from: Self.friend))
            await waitFor { !handle.privateChats.invitations.isEmpty }
            await handle.privateChats.accept(try #require(handle.privateChats.invitations.first))
            handle.attention.clear(ChatFeature.identifier)
            client.emit(.chatReceived(chat: Self.chat, message: " Friend: hi", isAction: false))
            await waitFor { handle.attention.counts[ChatFeature.identifier] == 1 }
            #expect(handle.attention.counts[ChatFeature.identifier] == 1)
            #expect(handle.chatVM.lines.isEmpty)
            handle.markDisconnected(reason: nil)
            #expect(handle.privateChats.isEmpty)
        }
    }
}

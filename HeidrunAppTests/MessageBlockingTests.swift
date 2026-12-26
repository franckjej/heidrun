import Foundation
import Testing
@testable import Heidrun
import HeidrunChat
import HeidrunCore
import HeidrunMessages
import HeidrunUI

/// A blocked sender must reach none of a connection's surfaces.
@MainActor
@Suite("Message blocking")
struct MessageBlockingTests {
    private static let pest = User(socket: 7, nickname: "Pest")
    private static let friend = User(socket: 8, nickname: "Friend")

    @MainActor
    private final class Recorder: NotificationPosting {
        var sounds: [SoundCue] = []
        var notified: [String] = []

        func post(_ event: NotificationCenterService.Event, host: HostIdentity) async {
            switch event {
            case let .privateMessage(senderName, _):
                notified.append("message \(senderName)")
            case let .chatInvite(senderName, _):
                notified.append("invite \(senderName)")
            default:
                break
            }
        }
    }

    /// Runs `body` with a started connection on its own defaults.
    private func withConnection(
        _ body: @MainActor (ConnectionHandle, ConnectionHandleFakeClient, Recorder, UserDefaults) async throws -> Void
    ) async throws {
        let suiteName = "MessageBlockingTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let client = ConnectionHandleFakeClient(roster: [Self.pest, Self.friend])
        let recorder = Recorder()
        let handle = ConnectionHandle(
            settings: ConnectionSettings(name: "Test", address: "hl.example.com"),
            client: client,
            defaults: defaults,
            blockList: BlockList(defaults: defaults),
            notificationService: recorder,
            playSound: { recorder.sounds.append($0) }
        )
        await handle.start()
        try await body(handle, client, recorder, defaults)
        handle.cancel()
    }

    private func waitFor(_ predicate: () -> Bool) async {
        for _ in 0..<200 where !predicate() {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private func invite(from socket: UInt16) -> HotlineEvent {
        .privateChatInvited(chat: ChatID(rawValue: 1), fromUser: socket, message: nil)
    }

    @Test("only the friend's message and invitation reach anything")
    func blockedReachesNothing() async throws {
        try await withConnection { handle, client, recorder, _ in
            handle.setBlocked(true, user: Self.pest)
            client.emit(.messageReceived(from: 7, message: "spam"))
            client.emit(invite(from: 7))
            client.emit(.messageReceived(from: 8, message: "hi"))
            client.emit(invite(from: 8))
            await waitFor { recorder.notified.count >= 2 && recorder.sounds.count >= 2 }
            #expect(recorder.notified == ["message Friend", "invite Friend"])
            #expect(recorder.sounds == [.serverMessage, .doorbell])
            #expect(handle.messagesVM.threads.map(\.id) == [8])
            #expect(handle.messagesVM.unreadMessageCount == 1)
            #expect(handle.attention.counts[ChatFeature.identifier] == 1)
        }
    }

    @Test("the refuse switches are read live")
    func switchesApplyLive() async throws {
        try await withConnection { handle, client, recorder, defaults in
            defaults.set(true, forKey: AppStorageKeys.refusePrivateMessages)
            defaults.set(true, forKey: AppStorageKeys.refuseChatInvitations)
            client.emit(.messageReceived(from: 8, message: "refused"))
            client.emit(invite(from: 8))
            client.emit(.broadcastReceived(message: "marker"))
            await waitFor { !recorder.sounds.isEmpty }
            #expect(recorder.sounds == [.serverMessage])
            #expect(handle.messagesVM.threads.isEmpty)

            defaults.set(false, forKey: AppStorageKeys.refusePrivateMessages)
            client.emit(.messageReceived(from: 8, message: "allowed"))
            await waitFor { !recorder.notified.isEmpty }
            #expect(recorder.notified == ["message Friend"])
        }
    }

    @Test("blocking keeps the conversation and clears its unread count; unblocking lets messages in again")
    func blockingMarksRead() async throws {
        try await withConnection { handle, client, _, _ in
            client.emit(.messageReceived(from: 7, message: "before"))
            await waitFor { handle.messagesVM.unreadMessageCount == 1 }
            handle.setBlocked(true, user: Self.pest)
            #expect(handle.messagesVM.threads.map(\.id) == [7])
            #expect(handle.messagesVM.unreadMessageCount == 0)
            #expect(handle.messageFilter.blockedSockets == [7])

            handle.setBlocked(false, user: Self.pest)
            client.emit(.messageReceived(from: 7, message: "after"))
            await waitFor { handle.messagesVM.unreadMessageCount == 1 }
            #expect(handle.messagesVM.threads.first?.messages.map(\.text) == ["before", "after"])
        }
    }

    @Test("Messages can block a correspondent, also after they left")
    func blockFromMessages() async throws {
        try await withConnection { handle, client, _, defaults in
            let messages = handle.messagesVM
            client.emit(.messageReceived(from: 7, message: "before"))
            await waitFor { messages.unreadMessageCount == 1 }
            #expect(messages.isBlocked(socket: 7) == false)
            messages.setBlocked(true, socket: 7)
            #expect(messages.isBlocked(socket: 7) == true)
            #expect(messages.unreadMessageCount == 0)
            #expect(handle.messageFilter.blockedSockets == [7])
            messages.setBlocked(false, socket: 7)
            #expect(messages.isBlocked(socket: 7) == false)

            client.emit(.userLeft(socket: 7))
            await waitFor { !messages.isOnline(socket: 7) }
            messages.setBlocked(true, socket: 7)
            #expect(messages.isBlocked(socket: 7) == true)
            #expect(BlockList(defaults: defaults).entries.map(\.nickname) == ["Pest"])
        }
    }

    @Test("the stored settings become the filter's switches")
    func readsSwitches() throws {
        let suiteName = "MessageBlockingTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        #expect(!MessageFilter.Switches(defaults: defaults).refusesMessages)
        defaults.set("Busy", forKey: AppStorageKeys.autoReplyText)
        #expect(MessageFilter.Switches(defaults: defaults).autoReply == nil)
        defaults.set(true, forKey: AppStorageKeys.autoReplyEnabled)
        #expect(MessageFilter.Switches(defaults: defaults).autoReply == "Busy")
    }
}

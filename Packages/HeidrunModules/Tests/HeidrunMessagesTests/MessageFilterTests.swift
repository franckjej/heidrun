import Foundation
import Testing
@testable import HeidrunMessages
import HeidrunCore

@MainActor
@Suite("MessageFilter")
struct MessageFilterTests {
    private static let pest = User(socket: 7, nickname: "Pest")
    private static let friend = User(socket: 8, nickname: "Friend")

    /// One connection with a filter, fed by hand.
    @MainActor
    private final class Harness {
        let filter: MessageFilter
        let blockList: BlockList
        var switches: MessageFilter.Switches {
            get { settings.switches }
            set { settings.switches = newValue }
        }
        private let settings = Settings()
        private let suiteName = "MessageFilterTests.\(UUID().uuidString)"
        private let defaults: UserDefaults
        private let input: AsyncStream<HotlineEvent>.Continuation
        private let output: AsyncStream<HotlineEvent>
        private let sent = SentMessages()

        init(sendFails: Bool = false) throws {
            defaults = try #require(UserDefaults(suiteName: suiteName))
            blockList = BlockList(defaults: defaults)
            let (events, continuation) = AsyncStream<HotlineEvent>.makeStream()
            input = continuation
            filter = MessageFilter(
                events: events,
                serverKey: "one:5500",
                blockList: blockList,
                switches: { [settings] in settings.switches },
                sendMessage: { [sent] text, socket in
                    await sent.append(text, socket)
                    if sendFails { throw CancellationError() }
                }
            )
            output = filter.makeStream()
        }

        func start(_ roster: [User] = [MessageFilterTests.pest, MessageFilterTests.friend]) {
            filter.start(roster: roster, ownSocket: 1)
        }

        func emit(_ events: HotlineEvent...) { events.forEach { input.yield($0) } }

        /// Lets the filter work through everything emitted so far.
        func settle() async {
            for _ in 0..<50 { await Task.yield() }
            try? await Task.sleep(for: .milliseconds(20))
        }

        /// Ends the input and returns the messages and invitations let through.
        func finish() async -> [String] {
            input.finish()
            var passed: [String] = []
            for await event in output {
                switch event {
                case let .messageReceived(_, message):
                    passed.append(message)
                case let .privateChatInvited(_, socket, _):
                    passed.append("invite \(socket)")
                case let .broadcastReceived(message):
                    passed.append("broadcast \(message)")
                default:
                    break
                }
            }
            defaults.removePersistentDomain(forName: suiteName)
            return passed
        }

        func sentMessages() async -> [String] {
            await settle()
            return await sent.all
        }
    }

    @MainActor
    private final class Settings {
        var switches = MessageFilter.Switches()
    }

    private actor SentMessages {
        private(set) var all: [String] = []
        func append(_ text: String, _ socket: UInt16) { all.append("\(socket): \(text)") }
    }

    private static func invite(from socket: UInt16) -> HotlineEvent {
        .privateChatInvited(chat: ChatID(rawValue: 1), fromUser: socket, message: nil)
    }

    @Test("everything passes in order when nothing is blocked, also from before the start")
    func passesInOrder() async throws {
        let harness = try Harness()
        harness.emit(.messageReceived(from: 7, message: "early"))
        harness.start()
        harness.emit(
            Self.invite(from: 7),
            .messageReceived(from: 8, message: "late")
        )
        #expect(await harness.finish() == ["early", "invite 7", "late"])
    }

    @Test("a blocked user's messages and invitations are dropped, others pass")
    func dropsBlockedUser() async throws {
        let harness = try Harness()
        harness.start()
        harness.filter.block(Self.pest)
        #expect(harness.filter.blockedSockets == [7])
        harness.emit(
            .messageReceived(from: 7, message: "spam"),
            Self.invite(from: 7),
            .messageReceived(from: 8, message: "hi"),
            .broadcastReceived(message: "notice")
        )
        #expect(await harness.finish() == ["hi", "broadcast notice"])
    }

    @Test("renaming doesn't shake off a block")
    func survivesRename() async throws {
        let harness = try Harness()
        harness.start()
        harness.filter.block(Self.pest)
        harness.emit(
            .userChanged(user: User(socket: 7, nickname: "Angel")),
            .messageReceived(from: 7, message: "spam")
        )
        #expect(await harness.finish().isEmpty)
    }

    @Test("a listed nickname is blocked on reconnect, a new one isn't")
    func reconnect() async throws {
        let harness = try Harness()
        harness.start()
        harness.filter.block(Self.pest)
        harness.emit(
            .userLeft(socket: 7),
            .userChanged(user: User(socket: 9, nickname: "pest")),
            .messageReceived(from: 9, message: "same name"),
            .userChanged(user: User(socket: 10, nickname: "Angel")),
            .messageReceived(from: 10, message: "new name")
        )
        #expect(await harness.finish() == ["new name"])
    }

    @Test("a listed nickname in the roster is blocked from the start, even after a rename")
    func listedInRoster() async throws {
        let harness = try Harness()
        _ = harness.blockList.add("Pest", on: "one:5500")
        harness.start()
        harness.emit(
            .userChanged(user: User(socket: 7, nickname: "Angel")),
            .messageReceived(from: 7, message: "spam")
        )
        #expect(await harness.finish().isEmpty)
    }

    @Test("a common nickname is blocked only until that user leaves")
    func sessionBlock() async throws {
        let guest = User(socket: 7, nickname: "guest")
        let harness = try Harness()
        harness.start([guest, User(socket: 8, nickname: "guest")])
        harness.filter.block(guest)
        #expect(harness.blockList.entries.isEmpty)
        harness.emit(
            .messageReceived(from: 7, message: "spam"),
            .messageReceived(from: 8, message: "other guest"),
            .userLeft(socket: 7),
            .userChanged(user: guest),
            .messageReceived(from: 7, message: "newcomer")
        )
        #expect(await harness.finish() == ["other guest", "newcomer"])
    }

    @Test("removing the nickname from the list lifts the block, even after a rename")
    func liftedFromList() async throws {
        let harness = try Harness()
        harness.start()
        harness.filter.block(Self.pest)
        harness.emit(.userChanged(user: User(socket: 7, nickname: "Angel")))
        await harness.settle()
        #expect(harness.filter.isBlocked(socket: 7))
        harness.blockList.remove("Pest", on: "one:5500")
        #expect(!harness.filter.isBlocked(socket: 7))
        harness.emit(.messageReceived(from: 7, message: "hi"))
        #expect(await harness.finish() == ["hi"])
    }

    @Test("Unblock works after a rename and for session blocks")
    func unblock() async throws {
        let guest = User(socket: 9, nickname: "guest")
        let harness = try Harness()
        harness.start([Self.pest, guest])
        harness.filter.block(Self.pest)
        harness.filter.block(guest)
        let renamed = User(socket: 7, nickname: "Angel")
        harness.emit(.userChanged(user: renamed))
        await harness.settle()
        harness.filter.unblock(renamed)
        harness.filter.unblock(guest)
        #expect(harness.filter.blockedSockets.isEmpty)
        #expect(harness.blockList.entries.isEmpty)
        _ = await harness.finish()
    }

    @Test("we can't block ourselves, and server notices always pass")
    func neverBlocksSelfOrServer() async throws {
        let myself = User(socket: 1, nickname: "Me")
        let harness = try Harness()
        harness.switches = .init(refusesMessages: true, refusesInvitations: true)
        harness.start([myself])
        harness.filter.block(myself)
        #expect(harness.filter.blockedSockets.isEmpty)
        harness.emit(
            .messageReceived(from: 0, message: "notice"),
            .messageReceived(from: 1, message: "note to self")
        )
        #expect(await harness.finish() == ["notice", "note to self"])
    }

    @Test("refusing messages lets through only people we wrote to, and still allows invitations")
    func refusesMessages() async throws {
        let harness = try Harness()
        harness.switches.refusesMessages = true
        harness.start()
        try await harness.filter.send("hello", to: 8)
        harness.emit(
            .messageReceived(from: 7, message: "refused"),
            .messageReceived(from: 8, message: "answer"),
            Self.invite(from: 7)
        )
        #expect(await harness.finish() == ["answer", "invite 7"])
        #expect(await harness.sentMessages() == ["8: hello"])
    }

    @Test("having written to someone doesn't undo a block")
    func blockBeatsWrittenTo() async throws {
        let harness = try Harness()
        harness.switches.refusesMessages = true
        harness.start()
        try await harness.filter.send("stop it", to: 7)
        harness.filter.block(Self.pest)
        harness.emit(.messageReceived(from: 7, message: "spam"))
        #expect(await harness.finish().isEmpty)
    }

    @Test("refusing invitations has no exceptions and leaves messages alone")
    func refusesInvitations() async throws {
        let harness = try Harness()
        harness.switches.refusesInvitations = true
        harness.start()
        try await harness.filter.send("hello", to: 8)
        harness.emit(
            Self.invite(from: 8),
            .messageReceived(from: 7, message: "hi")
        )
        #expect(await harness.finish() == ["hi"])
    }

    @Test("auto-reply goes out once per person, never to blocked people or for invitations")
    func autoReplies() async throws {
        let harness = try Harness()
        harness.switches = .init(refusesMessages: true, refusesInvitations: true, autoReply: "Busy")
        harness.start()
        harness.filter.block(Self.pest)
        harness.emit(
            .messageReceived(from: 7, message: "spam"),
            Self.invite(from: 8),
            .messageReceived(from: 8, message: "one"),
            .messageReceived(from: 8, message: "two")
        )
        #expect(await harness.finish().isEmpty)
        #expect(await harness.sentMessages() == ["8: Busy"])
    }

    @Test("no auto-reply when it's blank or messages aren't refused", arguments: [
        MessageFilter.Switches(refusesMessages: true, autoReply: " \n"),
        MessageFilter.Switches(refusesMessages: true, autoReply: nil),
        MessageFilter.Switches(refusesMessages: false, autoReply: "Busy")
    ])
    func noAutoReply(switches: MessageFilter.Switches) async throws {
        let harness = try Harness()
        harness.switches = switches
        harness.start()
        harness.emit(.messageReceived(from: 7, message: "hi"))
        _ = await harness.finish()
        #expect(await harness.sentMessages().isEmpty)
    }

    @Test("a failing auto-reply is ignored and doesn't count as writing to them")
    func failingAutoReply() async throws {
        let harness = try Harness(sendFails: true)
        harness.switches = .init(refusesMessages: true, autoReply: "Busy")
        harness.start()
        harness.emit(.messageReceived(from: 7, message: "one"))
        #expect(await harness.sentMessages() == ["7: Busy"])
        harness.emit(.messageReceived(from: 7, message: "two"))
        #expect(await harness.finish().isEmpty)
    }

    @Test("someone who left can be blocked by nickname, without touching who gets their socket next")
    func blockAfterLeaving() async throws {
        let harness = try Harness()
        harness.start()
        harness.emit(.userLeft(socket: 7))
        await harness.settle()
        #expect(!harness.filter.isBlocked(Self.pest))
        harness.filter.block(Self.pest)
        #expect(harness.filter.isBlocked(Self.pest))

        harness.emit(.userChanged(user: User(socket: 7, nickname: "Newcomer")), .messageReceived(from: 7, message: "hi"))
        await harness.settle()
        #expect(harness.filter.blockedSockets.isEmpty)

        harness.emit(.userChanged(user: User(socket: 9, nickname: "Pest")), .messageReceived(from: 9, message: "spam"))
        await harness.settle()
        #expect(harness.filter.blockedSockets == [9])

        harness.emit(.userLeft(socket: 9))
        await harness.settle()
        harness.filter.unblock(User(socket: 9, nickname: "Pest"))
        #expect(harness.blockList.entries.isEmpty)
        #expect(await harness.finish() == ["hi"])
    }

    @Test("the server, ourselves and departed guests can't be blocked")
    func whoCanBeBlocked() throws {
        let harness = try Harness()
        harness.start([Self.pest, User(socket: 9, nickname: "guest")])
        #expect(harness.filter.canBlock(Self.pest))
        #expect(harness.filter.canBlock(User(socket: 9, nickname: "guest")))
        #expect(harness.filter.canBlock(User(socket: 20, nickname: "Gone")))
        #expect(!harness.filter.canBlock(User(socket: 20, nickname: "guest")))
        #expect(!harness.filter.canBlock(User(socket: 0)))
        #expect(!harness.filter.canBlock(User(socket: 1, nickname: "Me")))
    }
}

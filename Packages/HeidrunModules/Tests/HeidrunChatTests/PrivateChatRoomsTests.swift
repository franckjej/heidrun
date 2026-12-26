import Foundation
import Testing
@testable import HeidrunChat
import HeidrunCore

@MainActor
@Suite("Private chat rooms")
struct PrivateChatRoomsTests {
    nonisolated private static let chat = ChatID(rawValue: 0xCAFE)
    nonisolated private static let me = User(socket: 1, nickname: "Me")
    nonisolated private static let friend = User(socket: 7, nickname: "Friend")
    nonisolated private static let other = User(socket: 8, nickname: "Other")

    /// Records what is sent; `failure` makes every request throw.
    private actor Server {
        private(set) var log: [String] = []
        var failure: HotlineError?

        func record(_ entry: String) throws {
            if let failure { throw failure }
            log.append(entry)
        }
        func fail(with error: HotlineError) { failure = error }
    }

    @MainActor
    private final class Setup {
        let server = Server()
        let rooms: PrivateChatRooms
        var failures: [String] = []
        var unreadCalls = 0
        private let continuation: AsyncStream<HotlineEvent>.Continuation

        init() {
            let (events, continuation) = AsyncStream<HotlineEvent>.makeStream()
            self.continuation = continuation
            let server = server
            rooms = PrivateChatRooms(events: events, actions: PrivateChatRooms.Actions(
                create: { socket in
                    try await server.record("create \(socket)")
                    return chat
                },
                join: { try await server.record("join \($0.rawValue)") },
                reject: { try await server.record("reject \($0.rawValue)") },
                leave: { try await server.record("leave \($0.rawValue)") },
                invite: { try await server.record("invite \($0) \($1.rawValue)") },
                send: { message, chat, _ in try await server.record("send \(message) \(chat?.rawValue ?? 0)") },
                changeSubject: { try await server.record("subject \($1) \($0.rawValue)") }
            ))
            rooms.present = { [weak self] error, _ in self?.failures.append(String(describing: error)) }
            rooms.onUnread = { [weak self] in self?.unreadCalls += 1 }
            rooms.start(roster: [me, friend, other], ownSocket: me.socket)
        }

        /// Sends events and waits until all of them were handled.
        func emit(_ events: HotlineEvent...) async {
            for event in events { continuation.yield(event) }
            let marker = User(socket: 999, nickname: UUID().uuidString)
            continuation.yield(.userChanged(user: marker))
            await waitUntil { self.rooms.knownUser(999)?.nickname == marker.nickname }
        }

        func waitUntil(_ condition: () -> Bool) async {
            for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
        }

        func invited(by user: User = friend, to chat: ChatID = chat) async {
            await emit(.privateChatInvited(chat: chat, fromUser: user.socket, message: nil))
        }

        /// A joined room with `friend` in it.
        func joinedRoom() async throws -> PrivateChatRooms.Room {
            await invited()
            await rooms.accept(try #require(rooms.invitations.first))
            await emit(.privateChatJoined(chat: chat, user: friend))
            return try #require(rooms.rooms.first)
        }
    }

    // MARK: Invitations

    @Test("an invitation is listed with the sender's nickname")
    func invitationListed() async {
        let setup = Setup()
        #expect(setup.rooms.isEmpty)
        await setup.invited()
        #expect(setup.rooms.invitations.map(\.nickname) == ["Friend"])
        #expect(setup.rooms.rooms.isEmpty)
        #expect(!setup.rooms.isEmpty)
    }

    @Test("a repeated invitation replaces the first")
    func repeatedInvitation() async {
        let setup = Setup()
        await setup.invited()
        await setup.invited(by: Self.other)
        #expect(setup.rooms.invitations.map(\.nickname) == ["Other"])
    }

    @Test("an invitation to a room we're in is ignored")
    func invitationToOwnRoom() async throws {
        let setup = Setup()
        _ = try await setup.joinedRoom()
        await setup.invited()
        #expect(setup.rooms.invitations.isEmpty)
    }

    @Test("accepting joins the room and shows it")
    func accept() async throws {
        let setup = Setup()
        await setup.invited()
        await setup.rooms.accept(try #require(setup.rooms.invitations.first))
        #expect(await setup.server.log == ["join \(Self.chat.rawValue)"])
        #expect(setup.rooms.invitations.isEmpty)
        #expect(setup.rooms.rooms.map(\.chat) == [Self.chat])
        #expect(setup.rooms.selection == Self.chat)
        #expect(setup.rooms.rooms.first?.members == [Self.me])
    }

    @Test("declining tells the server and opens nothing")
    func decline() async throws {
        let setup = Setup()
        await setup.invited()
        await setup.rooms.decline(try #require(setup.rooms.invitations.first))
        #expect(await setup.server.log == ["reject \(Self.chat.rawValue)"])
        #expect(setup.rooms.isEmpty)
    }

    @Test("an invitation goes away when its sender disconnects or is blocked")
    func invitationWithdrawn() async {
        let setup = Setup()
        await setup.invited()
        await setup.emit(.userLeft(socket: Self.friend.socket))
        #expect(setup.rooms.invitations.isEmpty)

        await setup.invited(by: Self.other)
        setup.rooms.dropInvitations(from: Self.other.socket)
        #expect(setup.rooms.invitations.isEmpty)
    }

    // MARK: Opening and closing

    @Test("starting a chat opens the room under the other person's name")
    func startChat() async throws {
        let setup = Setup()
        await setup.rooms.startChat(with: Self.friend)
        #expect(await setup.server.log == ["create 7"])
        #expect(setup.rooms.selection == Self.chat)
        #expect(setup.rooms.rooms.first?.members == [Self.me])
        #expect(setup.rooms.rooms.first?.title == "Friend")
    }

    @Test("a failed request opens nothing and is reported")
    func failedRequests() async throws {
        let setup = Setup()
        await setup.invited()
        await setup.server.fail(with: .notConnected)
        await setup.rooms.startChat(with: Self.friend)
        await setup.rooms.accept(try #require(setup.rooms.invitations.first))
        #expect(setup.rooms.rooms.isEmpty)
        #expect(setup.rooms.selection == nil)
        #expect(setup.failures.count == 2)
    }

    @Test("a refused join closes the room and passes on the server's message")
    func refusedJoin() async throws {
        let setup = Setup()
        await setup.invited()
        await setup.rooms.accept(try #require(setup.rooms.invitations.first))
        await setup.emit(.privateChatJoinRefused(chat: Self.chat, message: "No such chat"))
        #expect(setup.rooms.isEmpty)
        #expect(setup.rooms.selection == nil)
        #expect(setup.failures.count == 1)
        #expect(setup.failures.first?.contains("No such chat") == true)
    }

    @Test("leaving tells the server and returns to the public chat")
    func leave() async throws {
        let setup = Setup()
        _ = try await setup.joinedRoom()
        await setup.rooms.leave(Self.chat)
        #expect(await setup.server.log.last == "leave \(Self.chat.rawValue)")
        #expect(setup.rooms.isEmpty)
        #expect(setup.rooms.selection == nil)
    }

    @Test("cancelling closes everything")
    func cancel() async throws {
        let setup = Setup()
        _ = try await setup.joinedRoom()
        await setup.invited(by: Self.other, to: ChatID(rawValue: 2))
        setup.rooms.cancel()
        #expect(setup.rooms.isEmpty)
        #expect(setup.rooms.selection == nil)
    }

    // MARK: Members

    @Test("members follow joins, leaves, renames and disconnects, each person once")
    func members() async throws {
        let setup = Setup()
        let room = try await setup.joinedRoom()
        await setup.emit(
            .privateChatJoined(chat: Self.chat, user: Self.friend),
            .privateChatJoined(chat: Self.chat, user: Self.me),
            .privateChatJoined(chat: Self.chat, user: Self.other),
            .privateChatJoined(chat: ChatID(rawValue: 2), user: User(socket: 9, nickname: "Elsewhere"))
        )
        #expect(room.members.map(\.nickname) == ["Me", "Friend", "Other"])

        await setup.emit(.userChanged(user: User(socket: 7, nickname: "Renamed")))
        #expect(room.members.map(\.nickname) == ["Me", "Renamed", "Other"])

        await setup.emit(.privateChatLeft(chat: Self.chat, socket: 7), .userLeft(socket: 8))
        #expect(room.members == [Self.me])
    }

    @Test("inviting is offered for rooms the person isn't in")
    func invite() async throws {
        let setup = Setup()
        let room = try await setup.joinedRoom()
        #expect(setup.rooms.rooms(toInvite: Self.friend).isEmpty)
        #expect(setup.rooms.rooms(toInvite: Self.other).map(\.id) == [room.id])
        await setup.rooms.invite(Self.other, to: Self.chat)
        #expect(await setup.server.log.last == "invite 8 \(Self.chat.rawValue)")
    }

    @Test("a room is named by topic, then members, then the person it was opened with")
    func title() async throws {
        let setup = Setup()
        let room = try await setup.joinedRoom()
        await setup.emit(.privateChatJoined(chat: Self.chat, user: Self.other))
        #expect(room.title == "Friend, Other")
        await setup.emit(.privateChatLeft(chat: Self.chat, socket: 7), .privateChatLeft(chat: Self.chat, socket: 8))
        #expect(room.title == "Friend")
        await setup.emit(.privateChatSubjectChanged(chat: Self.chat, subject: "Plans"))
        await setup.waitUntil { room.title == "Plans" }
        #expect(room.title == "Plans")
    }

    @Test("long titles are cut in the switcher")
    func shortTitles() {
        #expect(ChatRoomSwitcher.shortened("Plans") == "Plans")
        #expect(ChatRoomSwitcher.shortened("abcdef", to: 5) == "abcd…")
    }

    // MARK: Lines and unread

    @Test("a room shows its own lines, and who enters and leaves once")
    func lines() async throws {
        let setup = Setup()
        let room = try await setup.joinedRoom()
        await setup.emit(
            .chatReceived(chat: nil, message: " Friend: public", isAction: false),
            .chatReceived(chat: Self.chat, message: " Friend: private", isAction: false),
            .privateChatJoined(chat: Self.chat, user: Self.friend),
            .privateChatLeft(chat: Self.chat, socket: 7),
            .userLeft(socket: 7)
        )
        await setup.waitUntil { room.viewModel.lines.count >= 3 }
        #expect(room.viewModel.lines.map(\.body) == ["Friend entered", "private", "Friend left"])
        room.viewModel.draft = "hi"
        try await room.viewModel.sendDraft()
        #expect(await setup.server.log.last == "send hi \(Self.chat.rawValue)")
    }

    @Test("unseen lines mark the room; the badge counts only while Chat is off screen")
    func unread() async throws {
        let setup = Setup()
        let room = try await setup.joinedRoom()
        let line = HotlineEvent.chatReceived(chat: Self.chat, message: " Friend: hi", isAction: false)
        setup.rooms.isVisible = true
        await setup.emit(line)
        #expect(!room.hasUnread)

        setup.rooms.selection = nil
        await setup.emit(line)
        #expect(room.hasUnread)
        #expect(setup.unreadCalls == 0)

        setup.rooms.selection = Self.chat
        #expect(!room.hasUnread)

        setup.rooms.isVisible = false
        await setup.emit(line)
        #expect(room.hasUnread)
        #expect(setup.unreadCalls == 1)

        setup.rooms.isVisible = true
        #expect(!room.hasUnread)
    }
}

import Foundation
import HeidrunCore
import Observation

/// The private chat rooms and open invitations of one connection. Hands
/// each room its own events, so public chat never sees them.
@Observable
@MainActor
public final class PrivateChatRooms {
    public struct Invitation: Identifiable, Hashable, Sendable {
        public let chat: ChatID
        public let socket: UInt16
        public let nickname: String
        public var id: ChatID { chat }
    }

    @Observable
    @MainActor
    public final class Room: Identifiable {
        public let chat: ChatID
        public let viewModel: ChatViewModel
        public internal(set) var members: [User]
        public internal(set) var hasUnread = false

        /// Whoever invited us, or whom we started the chat with.
        private let openedWith: String
        private let ownSocket: UInt16
        fileprivate let events: AsyncStream<HotlineEvent>.Continuation

        nonisolated public var id: ChatID { chat }

        /// Topic, else the others in the room, else `openedWith`.
        public var title: String {
            if !viewModel.subject.isEmpty { return viewModel.subject }
            let others = members.filter { $0.socket != ownSocket }.map(\.nickname)
            return others.isEmpty ? openedWith : others.joined(separator: ", ")
        }

        fileprivate init(
            chat: ChatID,
            openedWith: String,
            ownUser: User,
            actions: Actions,
            defaults: UserDefaults
        ) {
            let (stream, continuation) = AsyncStream<HotlineEvent>.makeStream()
            self.chat = chat
            self.openedWith = openedWith
            self.ownSocket = ownUser.socket
            self.members = [ownUser]
            self.events = continuation
            self.viewModel = ChatViewModel(
                events: stream,
                sendChat: actions.send,
                changeSubject: actions.changeSubject,
                resolveServerName: { openedWith },
                chatScope: chat,
                defaults: defaults
            )
            viewModel.start()
        }

        fileprivate func close() {
            events.finish()
            viewModel.cancel()
        }
    }

    /// The requests to the server.
    public struct Actions: Sendable {
        var create: @Sendable (UInt16) async throws -> ChatID
        var join: @Sendable (ChatID) async throws -> Void
        var reject: @Sendable (ChatID) async throws -> Void
        var leave: @Sendable (ChatID) async throws -> Void
        var invite: @Sendable (UInt16, ChatID) async throws -> Void
        var send: @Sendable (String, ChatID?, Bool) async throws -> Void
        var changeSubject: @Sendable (ChatID, String) async throws -> Void
    }

    public private(set) var rooms: [Room] = []
    public private(set) var invitations: [Invitation] = []

    /// The room on display; `nil` is the public chat.
    public var selection: ChatID? {
        didSet { markSelectedRead() }
    }

    /// Whether Chat is on screen in the key window. Kept by the host.
    public var isVisible = false {
        didSet { markSelectedRead() }
    }

    /// A room got a line while Chat was off screen.
    @ObservationIgnored public var onUnread: (@MainActor () -> Void)?
    /// Shows a failed request; the string is the alert's title.
    @ObservationIgnored public var present: @MainActor (Error, String) -> Void = { _, _ in }

    @ObservationIgnored private var roster: [UInt16: User] = [:]
    @ObservationIgnored private var ownSocket: UInt16 = 0
    @ObservationIgnored private var observationTask: Task<Void, Never>?

    private let events: AsyncStream<HotlineEvent>
    private let actions: Actions
    private let defaults: UserDefaults

    public init(events: AsyncStream<HotlineEvent>, actions: Actions, defaults: UserDefaults = .standard) {
        self.events = events
        self.actions = actions
        self.defaults = defaults
    }

    public var isEmpty: Bool { rooms.isEmpty && invitations.isEmpty }
    public var selectedRoom: Room? { room(selection) }

    // MARK: - Lifecycle

    public func start(roster: [User], ownSocket: UInt16) {
        guard observationTask == nil else { return }
        self.ownSocket = ownSocket
        replaceRoster(with: roster)
        observationTask = Task { [weak self, events] in
            for await event in events { self?.handle(event) }
        }
    }

    /// The server ends our memberships with the connection.
    public func cancel() {
        observationTask?.cancel()
        observationTask = nil
        rooms.forEach { $0.close() }
        rooms = []
        invitations = []
        selection = nil
    }

    // MARK: - Requests

    public func accept(_ invitation: Invitation) async {
        invitations.removeAll { $0.id == invitation.id }
        // Open first: members may arrive before the request returns.
        open(invitation.chat, with: invitation.nickname)
        do {
            try await actions.join(invitation.chat)
        } catch {
            close(invitation.chat)
            present(error, Self.joinFailedTitle)
        }
    }

    public func decline(_ invitation: Invitation) async {
        invitations.removeAll { $0.id == invitation.id }
        try? await actions.reject(invitation.chat)
    }

    /// Creates a room; the server invites `user`.
    public func startChat(with user: User) async {
        do {
            open(try await actions.create(user.socket), with: user.nickname)
        } catch {
            present(error, String(localized: "Couldn't start the chat", bundle: .module))
        }
    }

    public func invite(_ user: User, to chat: ChatID) async {
        do {
            try await actions.invite(user.socket, chat)
        } catch {
            present(error, String(localized: "Couldn't send the invitation", bundle: .module))
        }
    }

    public func leave(_ chat: ChatID) async {
        close(chat)
        try? await actions.leave(chat)
    }

    /// Rooms `user` can be invited to.
    public func rooms(toInvite user: User) -> [Room] {
        rooms.filter { room in !room.members.contains { $0.socket == user.socket } }
    }

    public func dropInvitations(from socket: UInt16) {
        invitations.removeAll { $0.socket == socket }
    }

    // MARK: - Events

    private func handle(_ event: HotlineEvent) {
        switch event {
        case let .privateChatInvited(chat, socket, _):
            receiveInvitation(to: chat, from: socket)
        case let .privateChatJoined(chat, user):
            add(roster[user.socket] ?? user, to: chat)
        case let .privateChatLeft(chat, socket):
            if let room = room(chat) { remove(socket, from: room) }
        case let .privateChatJoinRefused(chat, message):
            guard room(chat) != nil else { return }
            close(chat)
            present(HotlineError.serverError(id: 1, message: message), Self.joinFailedTitle)
        case let .privateChatSubjectChanged(chat, _):
            room(chat)?.events.yield(event)
        case let .chatReceived(chat, _, _):
            guard let room = room(chat) else { return }
            room.events.yield(event)
            if !isVisible { onUnread?() }
            if !(isVisible && selection == chat) { room.hasUnread = true }
        case let .userChanged(user):
            update(user)
        case let .userLeft(socket):
            roster[socket] = nil
            dropInvitations(from: socket)
            rooms.forEach { remove(socket, from: $0) }
        case let .userListReceived(users) where !users.isEmpty:
            replaceRoster(with: users)
        default:
            break
        }
    }

    private func receiveInvitation(to chat: ChatID, from socket: UInt16) {
        guard room(chat) == nil else { return }
        invitations.removeAll { $0.chat == chat }
        invitations.append(Invitation(chat: chat, socket: socket, nickname: displayName(of: socket)))
    }

    private func add(_ user: User, to chat: ChatID) {
        guard let room = room(chat), !room.members.contains(where: { $0.socket == user.socket }) else { return }
        room.members.append(user)
        room.events.yield(.privateChatJoined(chat: chat, user: user))
    }

    private func remove(_ socket: UInt16, from room: Room) {
        guard let index = room.members.firstIndex(where: { $0.socket == socket }) else { return }
        room.members.remove(at: index)
        room.events.yield(.privateChatLeft(chat: room.chat, socket: socket))
    }

    private func update(_ user: User) {
        roster[user.socket] = user
        for room in rooms {
            guard let index = room.members.firstIndex(where: { $0.socket == user.socket }) else { continue }
            room.members[index] = user
        }
    }

    // MARK: - Helpers

    private static var joinFailedTitle: String {
        String(localized: "Couldn't join the chat", bundle: .module)
    }

    private func room(_ chat: ChatID?) -> Room? {
        rooms.first { $0.chat == chat }
    }

    private func open(_ chat: ChatID, with nickname: String) {
        if room(chat) == nil {
            rooms.append(Room(
                chat: chat,
                openedWith: nickname,
                ownUser: roster[ownSocket] ?? User(socket: ownSocket),
                actions: actions,
                defaults: defaults
            ))
        }
        selection = chat
    }

    private func close(_ chat: ChatID) {
        room(chat)?.close()
        rooms.removeAll { $0.chat == chat }
        if selection == chat { selection = nil }
    }

    private func markSelectedRead() {
        guard isVisible, let room = selectedRoom, room.hasUnread else { return }
        room.hasUnread = false
    }

    private func replaceRoster(with users: [User]) {
        roster = Dictionary(users.map { ($0.socket, $0) }, uniquingKeysWith: { $1 })
    }

    func knownUser(_ socket: UInt16) -> User? { roster[socket] }

    private func displayName(of socket: UInt16) -> String {
        let nickname = roster[socket]?.nickname ?? ""
        return nickname.isEmpty ? String(localized: "(no name)", bundle: .module) : nickname
    }
}

extension PrivateChatRooms.Actions {
    public init(client: any HotlineClient) {
        self.init(
            create: { try await client.createPrivateChat(with: $0) },
            join: { try await client.joinPrivateChat($0) },
            reject: { try await client.rejectPrivateChat($0) },
            leave: { try await client.leavePrivateChat($0) },
            invite: { try await client.invite(socket: $0, to: $1) },
            send: { try await client.sendChat($0, in: $1, isAction: $2) },
            changeSubject: { try await client.changeChatSubject($1, in: $0) }
        )
    }
}

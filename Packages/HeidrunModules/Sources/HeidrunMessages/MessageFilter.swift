import Foundation
import HeidrunCore
import Observation

/// Drops private messages and chat invitations the user doesn't want,
/// ahead of everything that would show, sound or count them. One per
/// connection; consumers read `makeStream()` instead of `client.events`.
@Observable
@MainActor
public final class MessageFilter {
    /// The "refuse everyone" settings.
    public struct Switches: Sendable {
        public var refusesMessages: Bool
        public var refusesInvitations: Bool
        /// `nil` when auto-reply is off.
        public var autoReply: String?

        public init(refusesMessages: Bool = false, refusesInvitations: Bool = false, autoReply: String? = nil) {
            self.refusesMessages = refusesMessages
            self.refusesInvitations = refusesInvitations
            self.autoReply = autoReply
        }
    }

    /// Our own connection; can't be blocked.
    public private(set) var ownSocket: UInt16 = 0

    private var nicknames: [UInt16: String] = [:]
    /// Listed names each socket has used, normalized. Survives a rename.
    private var linkedNames: [UInt16: Set<String>] = [:]
    /// Blocked until they disconnect, because the nickname is too common.
    private var sessionBlocks: Set<UInt16> = []

    @ObservationIgnored private var writtenTo: Set<UInt16> = []
    @ObservationIgnored private var autoReplied: Set<UInt16> = []
    @ObservationIgnored private var observationTask: Task<Void, Never>?

    private let events: AsyncStream<HotlineEvent>
    private let output = EventBroadcaster()
    private let serverKey: String
    private let blockList: BlockList
    private let switches: @MainActor () -> Switches
    private let sendMessage: @Sendable (String, UInt16) async throws -> Void

    public init(
        events: AsyncStream<HotlineEvent>,
        serverKey: String,
        blockList: BlockList,
        switches: @escaping @MainActor () -> Switches,
        sendMessage: @escaping @Sendable (String, UInt16) async throws -> Void
    ) {
        self.events = events
        self.serverKey = serverKey
        self.blockList = blockList
        self.switches = switches
        self.sendMessage = sendMessage
    }

    // MARK: - Stream

    /// The filtered events. Ask before `start`, or early events are missed.
    public func makeStream() -> AsyncStream<HotlineEvent> {
        output.makeStream()
    }

    public func start(roster: [User], ownSocket: UInt16) {
        guard observationTask == nil else { return }
        self.ownSocket = ownSocket
        replaceRoster(with: roster)
        observationTask = Task { [weak self, events, output] in
            for await event in events {
                self?.handle(event)
            }
            output.finish()
        }
    }

    public func cancel() {
        observationTask?.cancel()
        observationTask = nil
    }

    // MARK: - Blocking

    public var blockedSockets: Set<UInt16> {
        Set(nicknames.keys.filter(isBlocked(socket:)))
    }

    public func isBlocked(socket: UInt16) -> Bool {
        if sessionBlocks.contains(socket) { return true }
        return knownNames(of: socket).contains { blockList.contains($0, on: serverKey) }
    }

    /// Someone who has left is judged by nickname alone: their socket
    /// number may go to the next person.
    public func isBlocked(_ user: User) -> Bool {
        isPresent(user) ? isBlocked(socket: user.socket) : blockList.contains(user.nickname, on: serverKey)
    }

    /// Not the server, ourselves, or someone gone whose nickname is too
    /// common to remember.
    public func canBlock(_ user: User) -> Bool {
        !isServerOrSelf(user.socket) && (isPresent(user) || BlockList.remembers(user.nickname))
    }

    public func block(_ user: User) {
        guard canBlock(user) else { return }
        guard isPresent(user) else {
            _ = blockList.add(user.nickname, on: serverKey)
            return
        }
        if blockList.add(user.nickname, on: serverKey) {
            linkedNames[user.socket, default: []].insert(BlockList.normalized(user.nickname))
        } else {
            sessionBlocks.insert(user.socket)
        }
    }

    public func unblock(_ user: User) {
        guard isPresent(user) else {
            blockList.remove(user.nickname, on: serverKey)
            return
        }
        for nickname in knownNames(of: user.socket) {
            blockList.remove(nickname, on: serverKey)
        }
        linkedNames[user.socket] = nil
        sessionBlocks.remove(user.socket)
    }

    // MARK: - Sending

    /// Send a message the user wrote. Whoever gets one may answer, even
    /// while messages are refused.
    public func send(_ message: String, to socket: UInt16) async throws {
        writtenTo.insert(socket)
        try await sendMessage(message, socket)
    }

    // MARK: - Private

    private func handle(_ event: HotlineEvent) {
        switch event {
        case let .userChanged(user):
            track(user)
        case let .userLeft(socket):
            forget(socket)
        case let .userListReceived(users) where !users.isEmpty:
            replaceRoster(with: users)
        case let .messageReceived(socket, _):
            guard allowsMessage(from: socket) else { return }
        case let .privateChatInvited(_, socket, _):
            guard allowsInvitation(from: socket) else { return }
        default:
            break
        }
        output.yield(event)
    }

    private func allowsMessage(from socket: UInt16) -> Bool {
        if isServerOrSelf(socket) { return true }
        if isBlocked(socket: socket) { return false }
        let current = switches()
        guard current.refusesMessages, !writtenTo.contains(socket) else { return true }
        if let autoReply = current.autoReply { sendAutoReply(autoReply, to: socket) }
        return false
    }

    private func allowsInvitation(from socket: UInt16) -> Bool {
        if isServerOrSelf(socket) { return true }
        return !isBlocked(socket: socket) && !switches().refusesInvitations
    }

    private func isPresent(_ user: User) -> Bool {
        nicknames[user.socket] != nil
    }

    private func isServerOrSelf(_ socket: UInt16) -> Bool {
        socket == 0 || socket == ownSocket
    }

    /// Once per person and connection, so two auto-replying clients can't loop.
    private func sendAutoReply(_ text: String, to socket: UInt16) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              autoReplied.insert(socket).inserted else { return }
        Task { [sendMessage] in try? await sendMessage(text, socket) }
    }

    private func knownNames(of socket: UInt16) -> Set<String> {
        var names = linkedNames[socket] ?? []
        if let nickname = nicknames[socket] { names.insert(nickname) }
        return names
    }

    private func track(_ user: User) {
        // The old name first: a rename mustn't shake off a block.
        for nickname in [nicknames[user.socket], user.nickname].compactMap(\.self)
        where blockList.contains(nickname, on: serverKey) {
            linkedNames[user.socket, default: []].insert(BlockList.normalized(nickname))
        }
        nicknames[user.socket] = user.nickname
    }

    private func replaceRoster(with users: [User]) {
        let present = Set(users.map(\.socket))
        nicknames.keys.filter { !present.contains($0) }.forEach(forget)
        users.forEach(track)
    }

    /// Servers reuse socket numbers; the next person starts clean.
    private func forget(_ socket: UInt16) {
        nicknames[socket] = nil
        linkedNames[socket] = nil
        sessionBlocks.remove(socket)
        writtenTo.remove(socket)
        autoReplied.remove(socket)
    }
}

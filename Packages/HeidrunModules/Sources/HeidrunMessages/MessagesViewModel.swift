import Foundation
import Observation
import HeidrunCore
import HeidrunChat
import HeidrunUI

/// Per-user direct-message threads.
///
/// Subscribes to `HotlineEvent.messageReceived` and groups incoming
/// messages by the remote user's `socket`. Outgoing replies are routed
/// through `sendPrivateMessage` and immediately appended to the local
/// thread so the UI feels responsive without waiting for the server echo
/// (Hotline doesn't echo private messages back).
@Observable
@MainActor
public final class MessagesViewModel {
    public enum Direction: Sendable, Hashable {
        case incoming
        case outgoing
    }

    public struct Message: Sendable, Identifiable, Hashable {
        public let id: UUID
        public let receivedAt: Date
        public let text: String
        public let direction: Direction

        public init(
            text: String,
            direction: Direction,
            receivedAt: Date = Date(),
            id: UUID = UUID()
        ) {
            self.id = id
            self.receivedAt = receivedAt
            self.text = text
            self.direction = direction
        }
    }

    public struct Thread: Sendable, Identifiable, Hashable {
        public let id: UInt16
        public var messages: [Message]
        /// Incoming messages not yet seen in a visible, active thread.
        public var unreadCount: Int
        public var hasUnread: Bool { unreadCount > 0 }
        /// Last seen nickname for this socket; falls back to here when
        /// the user has logged off and the live user-list no longer
        /// contains them. `icon` mirrors the same idea.
        public var cachedNickname: String?
        public var cachedIcon: UInt16?
        /// Last seen emoji avatar, cached like `cachedNickname`/`cachedIcon`
        /// so a logged-off correspondent keeps their emoji in the thread.
        public var cachedEmoji: String?

        public init(
            id: UInt16,
            messages: [Message] = [],
            unreadCount: Int = 0,
            cachedNickname: String? = nil,
            cachedIcon: UInt16? = nil,
            cachedEmoji: String? = nil
        ) {
            self.id = id
            self.messages = messages
            self.unreadCount = unreadCount
            self.cachedNickname = cachedNickname
            self.cachedIcon = cachedIcon
            self.cachedEmoji = cachedEmoji
        }
    }

    /// Threads in most-recent-activity-first order.
    public private(set) var threads: [Thread] = []

    /// `id` of the thread currently shown in the detail pane.
    public var activeThreadID: UInt16?

    /// Whether the Messages surface is actually on screen in a key window.
    /// Only a visible active thread counts as read; the host keeps this in
    /// sync. Becoming visible marks the active thread read.
    public var isVisible = false {
        didSet {
            if isVisible, !oldValue { markActiveThreadRead() }
        }
    }

    /// Two-way bound input field for the active thread.
    public var draft: String = ""

    /// Per-thread persisted transcript scroll intent. Lives on the
    /// (hoisted) view-model so each conversation's position survives the
    /// `SelectableTranscript` teardown a feature switch causes.
    @ObservationIgnored private var transcriptScrollAnchors: [UInt16: TranscriptScrollAnchor] = [:]

    public func transcriptScroll(for threadID: UInt16) -> TranscriptScrollAnchor {
        if let existing = transcriptScrollAnchors[threadID] { return existing }
        let anchor = TranscriptScrollAnchor()
        transcriptScrollAnchors[threadID] = anchor
        return anchor
    }

    /// Live user roster used to resolve a socket → nickname/icon and
    /// online/offline status. Held weakly so the connection handle can
    /// own both VMs without retaining cycles.
    private weak var userList: UserListViewModel?

    /// Fired every time an incoming PM lands. The host wires this to
    /// auto-switch to the Messages module and surface the originating
    /// thread; tests just leave it nil.
    public var onIncomingMessage: (@MainActor (UInt16) -> Void)?

    /// Fired whenever the number of unread threads may have changed. The
    /// host mirrors it into the connection's `AttentionState`.
    public var onUnreadChanged: (@MainActor (Int) -> Void)?

    /// Blocking, provided by the host. `nil` hides it.
    public struct Blocking {
        var isBlocked: @MainActor (User) -> Bool
        var canBlock: @MainActor (User) -> Bool
        var setBlocked: @MainActor (Bool, User) -> Void

        public init(
            isBlocked: @escaping @MainActor (User) -> Bool,
            canBlock: @escaping @MainActor (User) -> Bool,
            setBlocked: @escaping @MainActor (Bool, User) -> Void
        ) {
            self.isBlocked = isBlocked
            self.canBlock = canBlock
            self.setBlocked = setBlocked
        }
    }

    public var blocking: Blocking?

    /// Total unread messages across threads — what the badges show.
    public var unreadMessageCount: Int {
        threads.reduce(0) { $0 + $1.unreadCount }
    }

    private let events: AsyncStream<HotlineEvent>
    private let sendMessage: @Sendable (String, UInt16) async throws -> Void
    private var observationTask: Task<Void, Never>?

    public init(
        events: AsyncStream<HotlineEvent>,
        sendMessage: @escaping @Sendable (String, UInt16) async throws -> Void,
        userList: UserListViewModel? = nil
    ) {
        self.events = events
        self.sendMessage = sendMessage
        self.userList = userList
    }

    public convenience init(client: any HotlineClient, userList: UserListViewModel? = nil) {
        self.init(
            events: client.events,
            sendMessage: { [client] message, socket in
                try await client.sendPrivateMessage(message, to: socket)
            },
            userList: userList
        )
    }

    /// Start `observe()` in a managed Task. Idempotent — calling twice
    /// does nothing. Pair with `cancel()` from the connection handle so
    /// thread history survives module switches.
    public func start() {
        guard observationTask == nil else { return }
        observationTask = Task { [weak self] in
            await self?.observe()
        }
    }

    /// Stop the observation task started by `start()`. Safe to call
    /// when no task is running.
    public func cancel() {
        observationTask?.cancel()
        observationTask = nil
    }

    public func observe() async {
        for await event in events {
            if case let .messageReceived(socket, message) = event {
                appendIncoming(message: message, from: socket)
            }
        }
    }

    // MARK: - Roster lookup

    /// Live nickname when the user is still in the roster, otherwise
    /// the nickname captured the last time we exchanged a message with
    /// them. Returns nil only for sockets we've never seen.
    public func nickname(for socket: UInt16) -> String? {
        if let live = userList?.users.first(where: { $0.socket == socket }) {
            return live.nickname.isEmpty ? nil : live.nickname
        }
        return threads.first(where: { $0.id == socket })?.cachedNickname
    }

    /// Live icon ID when the user is still in the roster, otherwise the
    /// icon captured the last time we exchanged a message with them.
    public func icon(for socket: UInt16) -> UInt16? {
        if let live = userList?.users.first(where: { $0.socket == socket }) {
            return live.icon
        }
        return threads.first(where: { $0.id == socket })?.cachedIcon
    }

    public func emoji(for socket: UInt16) -> String? {
        if let live = userList?.users.first(where: { $0.socket == socket }) {
            return live.emoji
        }
        return threads.first(where: { $0.id == socket })?.cachedEmoji
    }

    /// True when the remote user is still in the live roster.
    public func isOnline(socket: UInt16) -> Bool {
        userList?.users.contains { $0.socket == socket } ?? false
    }

    /// `nil` when the correspondent can't be blocked.
    public func isBlocked(socket: UInt16) -> Bool? {
        guard let blocking else { return nil }
        let user = correspondent(for: socket)
        return blocking.canBlock(user) ? blocking.isBlocked(user) : nil
    }

    public func setBlocked(_ isBlocked: Bool, socket: UInt16) {
        blocking?.setBlocked(isBlocked, correspondent(for: socket))
    }

    private func correspondent(for socket: UInt16) -> User {
        User(socket: socket, nickname: nickname(for: socket) ?? "")
    }

    /// Mark the active thread as read.
    public func markActiveThreadRead() {
        guard let activeThreadID else { return }
        markRead(socket: activeThreadID)
    }

    public func markRead(socket: UInt16) {
        guard let index = threads.firstIndex(where: { $0.id == socket }) else { return }
        threads[index].unreadCount = 0
        notifyUnreadChanged()
    }

    /// Send the current draft to the active thread, then clear it.
    public func sendDraft() async throws {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let socket = activeThreadID else { return }
        try await send(text, to: socket)
        draft = ""
    }

    /// Send a message and add it to the conversation with that user,
    /// starting one if needed.
    public func send(_ text: String, to socket: UInt16) async throws {
        // Sending re-pins this thread to the bottom even if you'd scrolled
        // up reading history; the local echo below then scrolls into view.
        transcriptScroll(for: socket).followsBottom = true
        try await sendMessage(text, socket)
        appendOutgoing(message: text, to: socket)
    }

    /// Open or focus a thread with the given user.
    public func openThread(with socket: UInt16) {
        if !threads.contains(where: { $0.id == socket }) {
            threads.insert(Thread(id: socket), at: 0)
        }
        activeThreadID = socket
        markActiveThreadRead()
    }

    /// Drop a single conversation from the local cache. Hotline has no
    /// server-side concept of "delete a conversation" — private messages
    /// aren't persisted by the server — so this just clears the local
    /// thread. If it was the active one, the detail pane falls back to
    /// the "Pick a conversation" empty state.
    public func deleteConversation(socket: UInt16) {
        threads.removeAll { $0.id == socket }
        if activeThreadID == socket {
            activeThreadID = nil
            draft = ""
        }
        notifyUnreadChanged()
    }

    /// Clear every conversation. Same caveat as `deleteConversation`:
    /// local cache only.
    public func deleteAll() {
        threads.removeAll()
        activeThreadID = nil
        draft = ""
        notifyUnreadChanged()
    }

    /// Plain-text rendering of a single conversation, suitable for the
    /// drag-out payload and the clipboard. One line per message, prefixed
    /// with the timestamp and the nickname (or "Me" for outgoing).
    public func transcript(for socket: UInt16) -> String? {
        guard let thread = threads.first(where: { $0.id == socket }) else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let peer = nickname(for: socket) ?? "Unknown user"
        let lines = thread.messages.map { message -> String in
            let when = formatter.string(from: message.receivedAt)
            let who = message.direction == .outgoing ? "Me" : peer
            return "[\(when)] \(who): \(message.text)"
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Private

    private func appendIncoming(message: String, from socket: UInt16) {
        let line = Message(text: message, direction: .incoming)
        upsert(socket: socket) { thread in
            thread.messages.append(line)
            if !(isVisible && socket == activeThreadID) {
                thread.unreadCount += 1
            }
        }
        notifyUnreadChanged()
        onIncomingMessage?(socket)
    }

    private func notifyUnreadChanged() {
        onUnreadChanged?(unreadMessageCount)
    }

    private func appendOutgoing(message: String, to socket: UInt16) {
        let line = Message(text: message, direction: .outgoing)
        upsert(socket: socket) { thread in
            thread.messages.append(line)
        }
    }

    private func upsert(socket: UInt16, mutate: (inout Thread) -> Void) {
        let live = userList?.users.first(where: { $0.socket == socket })
        if let i = threads.firstIndex(where: { $0.id == socket }) {
            var thread = threads.remove(at: i)
            mutate(&thread)
            // Refresh the cached identity so a later disconnect doesn't
            // strand the thread with a stale label.
            if let live {
                thread.cachedNickname = live.nickname
                thread.cachedIcon = live.icon
                thread.cachedEmoji = live.emoji
            }
            threads.insert(thread, at: 0)
        } else {
            var thread = Thread(
                id: socket,
                cachedNickname: live?.nickname,
                cachedIcon: live?.icon,
                cachedEmoji: live?.emoji
            )
            mutate(&thread)
            threads.insert(thread, at: 0)
        }
    }
}

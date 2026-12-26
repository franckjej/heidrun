import Foundation
import AppKit
import Observation
import HeidrunCore
import HeidrunUI
import HeidrunChat
import HeidrunFiles
import HeidrunMessages
import HeidrunNews
import HeidrunAdmin

/// Per-connection bag of references the host window and TaskManager both
/// read from. Owns the long-lived feature VMs so chat history, file paths,
/// and the user roster survive module switches AND can be observed from a
/// second window. Created on `HostState`'s transition to `.connected`,
/// destroyed when it leaves. `cancel()` tears down every observation loop.
@MainActor
@Observable
final class ConnectionHandle: Identifiable {
    /// Unexpected disconnect flips to `.disconnected(reason:)` and leaves
    /// the handle in `ActiveConnections` so the TaskManager can offer
    /// Reconnect / Remove. User-initiated disconnect removes the handle
    /// entirely instead of leaving a tombstone.
    enum Phase: Sendable, Hashable {
        case connected
        case disconnected(reason: String?)
    }

    let id: UUID
    /// `var` so a TX 304 identity broadcast can sync `settings` with the
    /// wire state. The on-terminate session-restore snapshot reads
    /// `settings` per-handle — without this the restored connection
    /// would log in with the identity at *construction time* and skip
    /// whatever the user changed in Settings → Identity mid-session.
    var settings: ConnectionSettings
    let client: any HotlineClient
    let userListVM: UserListViewModel
    let chatVM: ChatViewModel
    let privateChats: PrivateChatRooms
    let filesVM: FilesViewModel
    let messagesVM: MessagesViewModel
    /// Drops unwanted messages and invitations before chat, messages,
    /// sounds and notifications see them.
    let messageFilter: MessageFilter
    /// News VMs hoisted here so the composer draft + browse state survive
    /// feature switches.
    let newsPlainVM: PlainNewsViewModel
    let newsThreadedVM: ThreadedNewsViewModel
    let soundCoordinator: SoundCoordinator
    let notificationCoordinator: NotificationCoordinator
    let broadcastVM: BroadcastViewModel
    /// Account-admin VM, hoisted here (like the others) so "Edit Account"
    /// from the roster can load an account into it before switching to the
    /// Admin module, and the editor state survives module switches.
    let adminVM: AdminViewModel

    /// Scene-scoped sink for user-facing errors. The feature VMs report
    /// into it via their `present` closures; `HostView` injects it into
    /// the environment and shows one alert bound to `current`.
    let errorPresenter: ErrorPresenter

    /// Per-feature unread counts for this window's sidebar and title.
    let attention = AttentionState()

    var phase: Phase = .connected

    /// When the session came up. Shown in the TaskManager.
    let connectedAt: Date
    /// Set on unexpected disconnect so the uptime freezes.
    private(set) var disconnectedAt: Date?

    /// Session length up to `now`, or up to the drop if disconnected.
    func connectionDuration(at now: Date = .now) -> TimeInterval {
        max(0, (disconnectedAt ?? now).timeIntervalSince(connectedAt))
    }

    /// The connected account's own privileges, from the server's "User
    /// Access" push (TX 354). UI-gating hint ONLY — the server enforces
    /// every privilege per request regardless. `hasPrivilegeInfo` tracks
    /// whether the server actually told us: gating is **fail-open** when it
    /// hasn't (server never sent 354, or a non-Heidrun server), so controls
    /// stay enabled and fall back to the optimistic "try → server-denied"
    /// path rather than disabling everything.
    private(set) var selfPrivileges: UserPrivileges = []
    private(set) var hasPrivilegeInfo: Bool = false
    private var privilegesTask: Task<Void, Never>?

    /// Enabled unless we KNOW the account lacks `privilege`. Fail-open while
    /// we have no privilege info.
    func permits(_ privilege: UserPrivileges) -> Bool {
        !hasPrivilegeInfo || selfPrivileges.contains(privilege)
    }

    /// Whether to enable the account-admin surface — any of the account
    /// **write** bits (or unknown privileges → fail-open). Deliberately
    /// excludes `.readUser` (canonically "Open User", bit 16): that's a
    /// view-only capability classic Hotline servers commonly grant guests,
    /// so counting it as "admin" wrongly lit up the Admin tab for MacDomain
    /// guests. Editing/creating/deleting accounts is what gates this.
    var canAdministerAccounts: Bool {
        !hasPrivilegeInfo
            || !selfPrivileges.isDisjoint(with: [.createUser, .modifyUser, .deleteUser])
    }

    /// Fetched via TX 212 `downloadBanner` shortly after login. `nil`
    /// while in flight or when the server has no banner.
    var serverBanner: ServerBanner?

    /// News flavour the server advertises, resolved once in `start()` from
    /// the login-reply version. Hoisted (like the news VMs) so the News view
    /// renders real content on its first frame instead of an async-resolved
    /// spinner — which otherwise breaks the sidebar feature-switch crossfade.
    /// `nil` only in the brief window before `start()` resolves it; the view
    /// falls back to resolving it itself then.
    private(set) var newsCapability: NewsCapability?

    /// Captured by `WindowAccessor` on HostView mount. Used by the
    /// TaskManager to bring this window forward on row double-click.
    weak var window: NSWindow?

    /// Trampolines into the owning `HostState`. `[weak hostState]` so a
    /// closed window doesn't keep the handle alive forever.
    var onDisconnect: (() -> Void)?
    var onReconnect: (() -> Void)?
    var onRemove: (() -> Void)?

    var displayName: String {
        settings.name.isEmpty ? settings.address : settings.name
    }

    var isLive: Bool {
        if case .connected = phase { return true }
        return false
    }

    init(
        settings: ConnectionSettings,
        client: any HotlineClient,
        connectedAt: Date = .now,
        defaults: UserDefaults = AppDataEnvironment.defaults,
        blockList: BlockList = .shared,
        notificationService: any NotificationPosting = NotificationCenterService.shared,
        playSound: @escaping @MainActor (SoundCue) -> Void = { SoundPlayer.shared.play($0) }
    ) {
        let handleID = UUID()
        self.id = handleID
        self.connectedAt = connectedAt
        self.settings = settings
        self.client = client
        let presenter = ErrorPresenter()
        self.errorPresenter = presenter
        let userListVM = UserListViewModel(client: client)
        self.userListVM = userListVM
        let messageFilter = MessageFilter(
            events: client.events,
            serverKey: NewsSurfaceMemory.serverKey(address: settings.address, port: settings.port),
            blockList: blockList,
            switches: { MessageFilter.Switches(defaults: defaults) },
            sendMessage: { [client] message, socket in
                try await client.sendPrivateMessage(message, to: socket)
            }
        )
        self.messageFilter = messageFilter
        self.chatVM = ChatViewModel(client: client, events: messageFilter.makeStream(), defaults: defaults)
        self.privateChats = PrivateChatRooms(
            events: messageFilter.makeStream(),
            actions: PrivateChatRooms.Actions(client: client),
            defaults: defaults
        )
        // Captured-on-init so the transfer-completion closure and every
        // coordinator post carry a stable identifier the notification
        // click handler can match against `id.uuidString`.
        let hostIdentity = HostIdentity(
            id: handleID.uuidString,
            displayName: settings.name.isEmpty ? settings.address : settings.name
        )
        self.filesVM = FilesViewModel(
            client: client,
            downloadFolderURL: { FilesFeature.resolveDownloadFolder(in: AppDataEnvironment.defaults) },
            onTransferFinished: { transferState in
                guard case .completed = transferState.status else { return }
                SoundPlayer.shared.play(.fileDone)
                Task { @MainActor in
                    await NotificationCenterService.shared.post(
                        .transferFinished(
                            filename: transferState.displayName,
                            direction: transferState.direction
                        ),
                        host: hostIdentity
                    )
                }
            },
            metadataSeed: ConnectionHandle.metadataSeed(for: settings),
            retriesFailedDownloads: {
                AppDataEnvironment.defaults.bool(forKey: AppStorageKeys.retryFailedDownloads)
            },
            present: { [presenter] error in presenter.present(error) }
        )
        self.messagesVM = MessagesViewModel(
            events: messageFilter.makeStream(),
            sendMessage: { [messageFilter] message, socket in
                try await messageFilter.send(message, to: socket)
            },
            userList: userListVM
        )
        self.newsPlainVM = PlainNewsViewModel(
            client: client,
            present: { [presenter] error in presenter.present(error) }
        )
        self.newsThreadedVM = ThreadedNewsViewModel(
            client: client,
            present: { [presenter] error in presenter.present(error) }
        )
        self.soundCoordinator = SoundCoordinator(events: messageFilter.makeStream(), play: playSound)
        self.notificationCoordinator = NotificationCoordinator(
            events: messageFilter.makeStream(),
            host: hostIdentity,
            userList: userListVM,
            service: notificationService
        )
        self.broadcastVM = BroadcastViewModel(client: client)
        self.adminVM = AdminViewModel(
            client: client,
            present: { [presenter] error in presenter.present(error) }
        )
        wireAttention()
        messagesVM.blocking = MessagesViewModel.Blocking(
            isBlocked: { [messageFilter] in messageFilter.isBlocked($0) },
            canBlock: { [messageFilter] in messageFilter.canBlock($0) },
            setBlocked: { [weak self] isBlocked, user in self?.setBlocked(isBlocked, user: user) }
        )
    }

    /// Block or unblock a user. Their conversation stays.
    func setBlocked(_ isBlocked: Bool, user: User) {
        if isBlocked {
            messageFilter.block(user)
            messagesVM.markRead(socket: user.socket)
            privateChats.dropInvitations(from: user.socket)
        } else {
            messageFilter.unblock(user)
        }
    }

    private func wireAttention() {
        let attention = self.attention
        messagesVM.onUnreadChanged = { count in
            attention.set(MessagesFeature.identifier, to: count)
        }
        chatVM.onAttention = { _ in
            attention.raise(ChatFeature.identifier)
        }
        privateChats.onUnread = {
            attention.raise(ChatFeature.identifier)
        }
        privateChats.present = { [errorPresenter] error, title in
            errorPresenter.present(error, title: title)
        }
        broadcastVM.onAttention = {
            attention.raise(ChatFeature.identifier)
        }
        newsPlainVM.onAttention = {
            attention.raise(NewsFeature.identifier)
        }
    }

    /// Stamp each `.heidrunpart` with the server identity that produced
    /// it. `nonisolated` so tests can drive it without a live connection.
    /// `serverName` falls back to `address` — the Resume sheet's
    /// "From <serverName>" reads badly when the friendly name is empty.
    nonisolated static func metadataSeed(
        for settings: ConnectionSettings
    ) -> @Sendable () -> PartialDownloadMetadata.SeedFields? {
        let serverName = settings.name.isEmpty ? settings.address : settings.name
        let seed = PartialDownloadMetadata.SeedFields(
            serverAddress: settings.address,
            serverPort: settings.port,
            serverLogin: settings.login,
            serverName: serverName
        )
        return { seed }
    }

    /// Called once on connection ready. Idempotent because each VM's
    /// start is.
    func start() async {
        // Self-privileges from "User Access" (TX 354). Capture the event
        // stream first (so a push can't slip between seed and subscribe),
        // then seed from the recorded value (non-empty ⇒ the server pushed
        // it before we got here), then observe live re-pushes (e.g. an admin
        // editing our account mid-session). Fail-open stays intact: empty +
        // no event ⇒ hasPrivilegeInfo false ⇒ controls enabled.
        let eventStream = client.events
        let connectionInfo = await client.connectionInfo
        let ownSocket = connectionInfo.connectionSocket
        privilegesTask = Task { [weak self] in
            for await event in eventStream {
                switch event {
                case let .userAccessReceived(privileges):
                    self?.selfPrivileges = privileges
                    self?.hasPrivilegeInfo = true
                    self?.filesVM.updatePrivileges(privileges)
                    self?.newsPlainVM.updatePrivileges(privileges)
                    self?.newsThreadedVM.updatePrivileges(privileges)
                case let .userChanged(user) where user.socket == ownSocket && !user.nickname.isEmpty:
                    // Server-side renames (agreement sheet, admin) must
                    // keep mention detection pointed at our current name.
                    self?.chatVM.localNickname = user.nickname
                default:
                    break
                }
            }
        }
        newsCapability = NewsCapability(serverVersion: connectionInfo.serverVersion)
        let seededPrivileges = connectionInfo.privileges
        if !seededPrivileges.isEmpty {
            selfPrivileges = seededPrivileges
            hasPrivilegeInfo = true
            filesVM.updatePrivileges(seededPrivileges)
            newsPlainVM.updatePrivileges(seededPrivileges)
            newsThreadedVM.updatePrivileges(seededPrivileges)
        }
        // Fetch the roster once and share with both chat (seeds its
        // join-event dedup set) and the user-list inspector. Otherwise
        // each VM fired its own TX 300, landing within 2 ms of each
        // other on every connect.
        let initialRoster: [User] = (try? await client.fetchUserList()) ?? []
        messageFilter.start(roster: initialRoster, ownSocket: ownSocket)
        chatVM.seed(initialRoster: initialRoster)
        // Prefer the roster's view of us — a URL connect has no nickname
        // in `settings`, and the server may have renamed us at login.
        let rosterNickname = initialRoster.first { $0.socket == ownSocket }?.nickname
        let fallbackNickname = settings.nickname.isEmpty ? NSFullUserName() : settings.nickname
        chatVM.localNickname = (rosterNickname?.isEmpty == false) ? rosterNickname! : fallbackNickname
        chatVM.start()
        privateChats.start(roster: initialRoster, ownSocket: ownSocket)
        messagesVM.start()
        newsPlainVM.start()
        await soundCoordinator.start()
        await notificationCoordinator.start()
        await broadcastVM.start()
        SoundPlayer.shared.play(.login)
        await notificationCoordinator.notifyConnected()
        await userListVM.start(initialRoster: initialRoster)
        // Fire-and-forget banner fetch. Any failure collapses to nil and
        // the HostView header just doesn't render the image strip.
        Task { @MainActor [weak self] in
            self?.serverBanner = try? await self?.client.downloadBanner()
        }
    }

    func cancel() {
        attention.clearAll()
        filesVM.stopDownloadRetries()
        messageFilter.cancel()
        chatVM.cancel()
        privateChats.cancel()
        messagesVM.cancel()
        newsPlainVM.cancel()
        soundCoordinator.cancel()
        notificationCoordinator.cancel()
        broadcastVM.cancel()
        userListVM.cancel()
        privilegesTask?.cancel()
        privilegesTask = nil
        SoundPlayer.shared.play(.logout)
    }

    /// Marks the handle dead but keeps it in the registry so the
    /// TaskManager can show the row. Stops the observation loops; leaves
    /// VM state intact (e.g. failed transfers stay visible). This is the
    /// only path that fires when the network drops without the server
    /// sending a clean close — when the server pushes `.disconnected`
    /// the notification also comes from `NotificationCoordinator`'s
    /// event loop.
    func markDisconnected(reason: String?, at disconnectDate: Date = .now) {
        guard case .connected = phase else { return }
        phase = .disconnected(reason: reason)
        disconnectedAt = disconnectDate
        let coordinator = notificationCoordinator
        // Post BEFORE `cancel()` so the coordinator is still alive.
        Task { @MainActor in
            await coordinator.notifyDisconnected(reason: reason)
        }
        cancel()
    }
}

extension ConnectionHandle: Hashable {
    nonisolated static func == (lhs: ConnectionHandle, rhs: ConnectionHandle) -> Bool {
        lhs.id == rhs.id
    }

    nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

import SwiftUI
import HeidrunAdmin
import HeidrunCore
import HeidrunUI
import CommonTools

/// Trailing-column inspector showing the current server's user roster.
/// Selection drives the toolbar/context-menu actions; double-click is a
/// shortcut for "Send Message". The roster list itself is an AppKit
/// `NSTableView` (`UserTableView`) — a SwiftUI `Table` with a per-row
/// drag-out fights its own click selection.
public struct UserListInspector: View {
    @Bindable public var viewModel: UserListViewModel
    /// Private rooms; the list shows the selected room's members.
    public var privateChats: PrivateChatRooms?
    public var onSendMessage: (User) -> Void
    public var onStartPrivateChat: (User) -> Void
    /// Whether the account may start private chats. Defaults `true` (fail-open).
    public var canStartChat: Bool
    public var onGetInfo: (User) -> Void
    /// Edit the selected user's server account. The host resolves their
    /// login and opens the Admin module; guests (no account) surface a
    /// message instead.
    public var onEditAccount: (User) -> Void
    public var onDisconnect: (User) -> Void
    /// Block (`true`) or unblock (`false`) a user.
    public var onSetBlocked: (Bool, User) -> Void
    /// Marked in the list and offered "Unblock".
    public var blockedSockets: Set<UInt16>
    /// Our own row; can't be blocked.
    public var ownSocket: UInt16?
    /// Whether the connected account may administer accounts. Drives the
    /// enabled state of the "Edit Account" button (which opens the account
    /// editor). UI hint from "User Access"; the server still enforces it.
    /// Defaults `true` (fail-open).
    public var canEditAccounts: Bool
    /// Whether the connected account may disconnect (kick) users. Drives the
    /// enabled state of the Disconnect button — a UI hint from the server's
    /// "User Access" push; the server still enforces it. Defaults `true`
    /// (fail-open) so servers that don't advertise privileges behave as before.
    public var canDisconnect: Bool
    /// Optional fetch for a user's full info. Retained for API stability
    /// (the AppKit row drag-out exports basic local info synchronously).
    public var fetchUserInfo: (@Sendable (User) async throws -> UserInfo)?
    /// Local "theme" — a banner stripe painted behind the whole user
    /// list. `0` (the default) means no backdrop.
    public var bannerID: UInt16

    @State private var selection: UInt16?

    public init(
        viewModel: UserListViewModel,
        privateChats: PrivateChatRooms? = nil,
        bannerID: UInt16 = 0,
        onSendMessage: @escaping (User) -> Void,
        onStartPrivateChat: @escaping (User) -> Void = { _ in },
        onGetInfo: @escaping (User) -> Void,
        onEditAccount: @escaping (User) -> Void = { _ in },
        onDisconnect: @escaping (User) -> Void = { _ in },
        onSetBlocked: @escaping (Bool, User) -> Void = { _, _ in },
        blockedSockets: Set<UInt16> = [],
        ownSocket: UInt16? = nil,
        canDisconnect: Bool = true,
        canEditAccounts: Bool = true,
        canStartChat: Bool = true,
        fetchUserInfo: (@Sendable (User) async throws -> UserInfo)? = nil
    ) {
        self.viewModel = viewModel
        self.privateChats = privateChats
        self.canStartChat = canStartChat
        self.bannerID = bannerID
        self.onSendMessage = onSendMessage
        self.onStartPrivateChat = onStartPrivateChat
        self.onGetInfo = onGetInfo
        self.onEditAccount = onEditAccount
        self.onDisconnect = onDisconnect
        self.onSetBlocked = onSetBlocked
        self.blockedSockets = blockedSockets
        self.ownSocket = ownSocket
        self.canDisconnect = canDisconnect
        self.canEditAccounts = canEditAccounts
        self.fetchUserInfo = fetchUserInfo
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            list
                .padding(.bottom, .xxsmall)
        }
        .background(alignment: .top) { bannerBackdrop }
    }

    /// Stretched 16x1 banner behind the user list — vertical color bands
    /// across the column. Low opacity so the rows stay legible. Only
    /// renders when `bannerID` resolves to a known banner.
    @ViewBuilder
    private var bannerBackdrop: some View {
        if bannerID != 0, let bannerImage = IconCatalog.shared.banners.cgImage(forID: Int(bannerID)) {
            Image(decorative: bannerImage, scale: 1, orientation: .up)
                .resizable()
                .interpolation(.medium)
                .opacity(0.35)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Header

    /// Compact action bar above the user list. Each button targets the
    /// currently-selected user; all four are disabled until the user
    /// picks a row. Same vertical metrics as the news/chat header so
    /// the three bars line up across the window.
    private var header: some View {
        HStack(spacing: Spacing.xxsmall.rawValue) {
            ActionButton(
                title: "Send Message",
                systemImage: "envelope",
                isEnabled: selectedUser != nil,
                bundle: .module
            ) {
                if let user = selectedUser { onSendMessage(user) }
            }

            ActionButton(
                title: "Start Chat",
                systemImage: "bubble.left.and.bubble.right",
                isEnabled: canStartChat && selectedUser != nil && selection != ownSocket,
                bundle: .module
            ) {
                if let user = selectedUser { onStartPrivateChat(user) }
            }

            ActionButton(
                title: "Get Info",
                systemImage: "info.circle",
                isEnabled: selectedUser != nil,
                bundle: .module
            ) {
                if let user = selectedUser { onGetInfo(user) }
            }

            ActionButton(
                title: "Edit Account",
                systemImage: HeidrunAdmin.AdminFeature.systemImage,
                isEnabled: selectedUser != nil && canEditAccounts,
                bundle: .module
            ) {
                if let user = selectedUser { onEditAccount(user) }
            }
            .help(canEditAccounts
                ? String(localized: "Edit the selected user's server account", bundle: .module)
                : String(localized: "Your account isn't allowed to administer accounts", bundle: .module))

            Spacer(minLength: Spacing.xxsmall.rawValue)

            ActionButton(
                title: "Disconnect User",
                systemImage: "xmark.circle",
                isEnabled: selectedUser != nil && canDisconnect,
                role: .destructive,
                bundle: .module
            ) {
                if let user = selectedUser { onDisconnect(user) }
            }
            .help(canDisconnect
                ? String(localized: "Disconnect the selected user", bundle: .module)
                : String(localized: "Your account isn't allowed to disconnect users", bundle: .module))
        }
        .font(.subheadline)
        .padding(.horizontal, .small)
        .padding(.vertical, .xxxsmall)
        .padding(.horizontal, .xsmall)
        .frame(height: 40)
        .background(.background)
    }

    private var selectedUser: User? {
        guard let socket = selection else { return nil }
        return users.first(where: { $0.socket == socket })
    }

    /// Everyone, or the selected private room's members as the roster
    /// knows them.
    private var users: [User] {
        guard let room = privateChats?.selectedRoom else { return viewModel.users }
        return room.members.map { member in
            viewModel.users.first { $0.socket == member.socket } ?? member
        }
    }

    // MARK: - List

    private var list: some View {
        VStack(spacing: 0) {
            if let loadError = viewModel.loadError {
                Text("Couldn't fetch user list: \(loadError)", bundle: .module)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, .small)
                    .padding(.vertical, .xxsmall)
                Divider()
            }
            UserTableView(
                users: users,
                blockedSockets: blockedSockets,
                ownSocket: ownSocket,
                selection: $selection,
                actions: UserRowActions(
                    sendMessage: onSendMessage,
                    startPrivateChat: onStartPrivateChat,
                    getInfo: onGetInfo,
                    editAccount: onEditAccount,
                    disconnect: onDisconnect,
                    setBlocked: onSetBlocked,
                    roomsToInvite: { privateChats?.rooms(toInvite: $0) ?? [] },
                    invite: { user, chat in Task { await privateChats?.invite(user, to: chat) } },
                    canStartChat: canStartChat,
                    canEditAccounts: canEditAccounts,
                    canDisconnect: canDisconnect
                )
            )
            // Drop a stale selection when its user leaves.
            .onChange(of: users) { _, _ in
                if let selectedSocket = selection,
                   !users.contains(where: { $0.socket == selectedSocket }) {
                    selection = nil
                }
            }
        }
    }
}

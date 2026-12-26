import SwiftUI
import HeidrunCore
import HeidrunUI
import CommonTools
import HeidrunChat
import HeidrunFiles
import HeidrunMessages
import HeidrunNews
import HeidrunAdmin

struct HostView: View {
    let client: any HotlineClient
    let features: [any HeidrunFeature.Type]
    var state: HostState?

    @SceneStorage("Heidrun.selectedFeature") private var selectedIdentifier: String?
    @AppStorage(AppStorageKeys.defaultBannerID) private var defaultBannerID: Int = 0
    @State private var imRecipient: User?
    @State private var infoRecipient: User?
    @State private var disconnectCandidate: User?
    @Environment(\.controlActiveState) private var controlActiveState
    @AppStorage(AppStorageKeys.sidebarBadges) private var sidebarBadges: Bool = true
    @AppStorage(AppStorageKeys.flashWindowTitle) private var flashWindowTitle: Bool = true
    @State private var titlePulseTask: Task<Void, Never>?
    @State private var sidebarPulse: SidebarPulse?
    @State private var lastCounts: [String: Int] = [:]
    /// Window-space tops of the sidebar and detail columns. The detail top
    /// moves with the toolbar and an optional window tab bar; the sidebar
    /// pads by the difference so the banner lines up with the chat header.
    @State private var sidebarTop: CGFloat = 0
    @State private var detailTop: CGFloat = 0

    private var handle: ConnectionHandle? { state?.currentHandle }
    private var errorPresenter: ErrorPresenter? { handle?.errorPresenter }
    private var userListVM: UserListViewModel? { handle?.userListVM }
    private var filesVM: FilesViewModel? { handle?.filesVM }
    private var messagesVM: MessagesViewModel? { handle?.messagesVM }
    private var newsPlainVM: PlainNewsViewModel? { handle?.newsPlainVM }
    private var newsThreadedVM: ThreadedNewsViewModel? { handle?.newsThreadedVM }
    private var newsCapability: NewsCapability? { handle?.newsCapability }
    private var adminVM: AdminViewModel? { handle?.adminVM }
    private var broadcastVM: BroadcastViewModel? { handle?.broadcastVM }
    private var attention: AttentionState? { handle?.attention }
    private var isKeyWindow: Bool { controlActiveState == .key }

    /// `address:port` for per-server preference scoping (window frames,
    /// sort orders) — unique within the user's bookmark set.
    private var serverIdentifier: String? {
        guard let settings = handle?.settings else { return nil }
        return "\(settings.address):\(settings.port)"
    }

    private var showsUserList: Bool {
        currentFeature()?.wantsUserListInspector ?? false
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { sidebarTop = $0 }
                .background(CPAVisualEffectView(material: NSVisualEffectView.Material.sidebar, blendingMode: .behindWindow, state: .followsWindowActiveState, cornerRadius: .zero))
                .ignoresSafeArea()
                // marks the seam from window top to bottom.
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(Color(.black).opacity(0.2))
                        .frame(width: 1)
                        .ignoresSafeArea()
                }
                // Outermost so the split view sees it through the wrappers.
                .navigationSplitViewColumnWidth(min: 200, ideal: 280, max: 303)
        } detail: {
            detailPane
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { detailTop = $0 }
                .background(.background)
                .overlay(alignment: .bottom) {
                    if let state {
                        StatusBar(state: state, userCount: userListVM?.users.count, transferCount: activeTransferCount)
                            .padding([.bottom, .trailing], .xsmall)
                    }
                }
        }
        .navigationSubtitle(addressSubtitle)
        .toolbar {
            if let state {
                HostToolbar(state: state, transferCount: activeTransferCount)
            }
        }
        .background(WindowAccessor { [weak state] window in
            // Capture `state` WEAKLY: this closure is stored in an NSView
            // inside the window's own view tree, so capturing the whole
            // HostView (→ strong `state` + `client`) anchored the connected
            // scene and leaked HostState + its closeGuard + reconnect
            // coordinator past window close.
            // Park the window so the TaskManager can front it.
            state?.currentHandle?.window = window
            // Close guard + toolbar-hairline suppression are installed at
            // RootView level so they cover the connecting / failed phases too.
        })
        .onAppear { [state] in
            if selectedIdentifier == nil {
                selectedIdentifier = features.first?.identifier
            }
            // Auto-switch to Messages on PM. Re-bind on every appearance
            // so a freshly-built handle's VM gets a live closure. Only a
            // key window opens the thread — a background window keeps it
            // unread so the badge and title marker can show it.
            messagesVM?.onIncomingMessage = { [weak state] socket in
                selectedIdentifier = MessagesFeature.identifier
                if NSApp.isActive, state?.currentHandle?.window?.isKeyWindow == true {
                    messagesVM?.openThread(with: socket)
                }
            }
        }
        .onAppear { clearVisibleAttention() }
        .onChange(of: selectedIdentifier) { clearVisibleAttention() }
        .onChange(of: controlActiveState) { clearVisibleAttention() }
        .onChange(of: attention?.pulseToken) { _, token in
            guard let token, token > 0 else { return }
            handlePulse(token: token)
        }
        .sheet(item: $imRecipient) { user in
            IMSendSheet(
                recipient: user,
                onSend: { body in
                    guard let handle else {
                        throw NSError(
                            domain: "Heidrun.HostView",
                            code: -1,
                            userInfo: [NSLocalizedDescriptionKey: "Disconnected"]
                        )
                    }
                    try await handle.messagesVM.send(body, to: user.socket)
                },
                onDismiss: { imRecipient = nil }
            )
        }
        .sheet(item: $infoRecipient) { user in
            UserInfoSheet(
                nickname: user.nickname,
                iconID: Int(user.icon),
                emoji: user.emoji,
                fetch: {
                    guard let vm = userListVM else {
                        throw NSError(
                            domain: "Heidrun.HostView",
                            code: -1,
                            userInfo: [NSLocalizedDescriptionKey: "user list not ready"]
                        )
                    }
                    return try await vm.requestInfo(for: user.socket)
                },
                onDismiss: { infoRecipient = nil }
            )
        }
        .alert(
            "Disconnect \(disconnectCandidate?.nickname ?? "user")?",
            isPresented: Binding(
                get: { disconnectCandidate != nil },
                set: { if !$0 { disconnectCandidate = nil } }
            ),
            presenting: disconnectCandidate
        ) { user in
            Button("Disconnect", role: .destructive) {
                Task {
                    _ = try? await userListVM?.disconnect(socket: user.socket)
                    disconnectCandidate = nil
                }
            }
            Button("Cancel", role: .cancel) { disconnectCandidate = nil }
        } message: { _ in
            Text("They'll be dropped from the server. Server admin privileges may be required.")
        }
        .alert(
            "Server broadcast",
            isPresented: Binding(
                get: { broadcastVM?.current != nil },
                set: { presented in
                    if !presented { broadcastVM?.dismissCurrent() }
                }
            ),
            presenting: broadcastVM?.current
        ) { _ in
            Button("OK", role: .cancel) { }
        } message: { entry in
            Text(entry.message)
        }
        // Single scene-root alert for every VM/sheet error routed through
        // the connection's ErrorPresenter.
        .alert(
            errorPresenter?.current?.title ?? "",
            isPresented: Binding(
                get: { errorPresenter?.current != nil },
                set: { presented in if !presented { errorPresenter?.dismiss() } }
            ),
            presenting: errorPresenter?.current
        ) { _ in
            Button("OK", role: .cancel) { errorPresenter?.dismiss() }
        } message: { presented in
            Text(presented.message)
        }
        // Make the presenter reachable from nested views and sheets.
        .environment(errorPresenter)
        // Agreement sheet is at RootView level so it floats over
        // `ConnectingPane` while the connect Task waits for the user.
    }

    private var activeTransferCount: Int {
        filesVM?.transfers.values.filter { $0.status == .running }.count ?? 0
    }

    private var addressSubtitle: String {
        Self.addressSubtitle(for: state?.lastAttemptedSettings)
    }

    /// Lock emoji (🔒 TLS / 🔓 cleartext) — emoji not SF Symbol because
    /// the AppKit titlebar font can't render `Image(systemName:)`.
    nonisolated static func addressSubtitle(for settings: ConnectionSettings?) -> String {
        guard let settings else { return "" }
        // Double space because the subtitle is smaller than the title
        // and a single space reads too tight against the emoji.
        let lock = settings.useTLS ? "🔒 " : "🔓 "
        return "\(lock) \(settings.address):\(settings.port)"
    }

    /// Window-title text. Stamped by `RootView` (DocumentGroup overrides
    /// `navigationTitle`), kept here next to the attention logic.
    nonisolated static func title(
        serverName: String,
        isConnected: Bool,
        attentionTotal: Int,
        pulsing: Bool
    ) -> String {
        let dot = isConnected ? "🟢" : "🔴"
        if pulsing { return "● \(dot) \(serverName)" }
        if attentionTotal > 0 { return "(\(attentionTotal)) \(dot) \(serverName)" }
        return "\(dot) \(serverName)"
    }

    /// Viewing a feature in the key window clears its badge. Messages is
    /// authoritative from its own unread threads, so it's left alone.
    private func clearVisibleAttention() {
        messagesVM?.isVisible = isKeyWindow && selectedIdentifier == MessagesFeature.identifier
        handle?.privateChats.isVisible = isKeyWindow && selectedIdentifier == ChatFeature.identifier
        guard isKeyWindow, let selected = selectedIdentifier, selected != MessagesFeature.identifier else { return }
        attention?.clear(selected)
        lastCounts = attention?.counts ?? [:]
    }

    /// Flash the row whose count grew (tracked via `lastCounts`) unless it
    /// is the visible feature in the key window.
    private func handlePulse(token: Int) {
        let counts = attention?.counts ?? [:]
        let grown = counts.first { featureID, count in count > (lastCounts[featureID] ?? 0) }?.key
        lastCounts = counts
        if let grown, !(isKeyWindow && selectedIdentifier == grown) {
            sidebarPulse = SidebarPulse(featureID: grown, token: token)
        }
        guard flashWindowTitle, !(isKeyWindow && selectedIdentifier == grown) else { return }
        guard let attention else { return }
        titlePulseTask?.cancel()
        titlePulseTask = Task { @MainActor in
            for _ in 0..<3 {
                attention.titlePulsing = true
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled { break }
                attention.titlePulsing = false
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled { break }
            }
            attention.titlePulsing = false
        }
    }

    // MARK: - Layout variants

    /// Single NavigationSplitView structure across all features so
    /// toolbar placements stay stable when modules switch.
    @ViewBuilder
    private var detailPane: some View {
        if showsUserList {
            HSplitView {
                featureContent
                    .frame(minWidth: 300)
                userListColumn
                    .frame(minWidth: 220, idealWidth: 240, maxWidth: 320)
            }
        } else {
            featureContent
        }
    }

    // MARK: - Shared columns

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            serverBannerHeader

            FeatureSidebarTableView(
                features: features,
                selection: $selectedIdentifier,
                disabledIdentifiers: (handle?.canAdministerAccounts ?? true)
                    ? []
                    : [AdminFeature.identifier],
                badges: sidebarBadges ? (attention?.counts ?? [:]) : [:],
                pulse: sidebarPulse
            )
        }
        .padding(.top, max(detailTop - sidebarTop, 0) + FilledHeaderBoxModifier.outerPadding.rawValue)
    }

    /// Server banner (JPEG/GIF/BMP/PICT from TX 212). Empty for no
    /// banner; `.url` banners are unsupported in v1.
    @ViewBuilder
    private var serverBannerHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let banner = handle?.serverBanner,
               banner.kind != .url,
               let nsImage = NSImage(data: banner.data) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
                    // A banner shorter than the header box centres on it.
                    .frame(minHeight: FilledHeaderBoxModifier.boxHeight)
                    .frame(maxWidth: .infinity, maxHeight: 100, alignment: .top)
                    .padding(.horizontal, .small)
                    .padding(.bottom, .xxxsmall)
                    .accessibilityLabel("Server banner")
            } else {
                Spacer()
            }
        }
        .frame(height: 100, alignment: .top)
    }

    @ViewBuilder
    private var featureContent: some View {
        // Hoisted VMs (chat/files/news/messages) survive feature
        // switches. Everything else uses `makeContentView(client:)`.
        if selectedIdentifier == ChatFeature.identifier, let handle {
            ChatRoomsView(publicChat: handle.chatVM, rooms: handle.privateChats)
        } else if selectedIdentifier == FilesFeature.identifier, let vm = filesVM {
            FilesView(viewModel: vm, serverIdentifier: serverIdentifier)
        } else if selectedIdentifier == MessagesFeature.identifier, let vm = messagesVM {
            MessagesView(viewModel: vm)
        } else if selectedIdentifier == NewsFeature.identifier,
                  let plainVM = newsPlainVM, let threadedVM = newsThreadedVM {
            HostedNewsView(plain: plainVM, threaded: threadedVM, client: client, capability: newsCapability)
        } else if selectedIdentifier == AdminFeature.identifier, let vm = adminVM {
            // Use the hoisted Admin VM (not a fresh makeContentView one) so
            // "Edit Account" from the roster can load an account into it
            // before switching here.
            AdminView(viewModel: vm)
        } else if let selected = currentFeature() {
            selected.makeContentView(client: client)
        } else {
            ContentUnavailableView(
                "Pick a feature",
                systemImage: "sidebar.left",
                description: Text("Choose a tab in the sidebar to get started.")
            )
        }
    }

    @ViewBuilder
    private var userListColumn: some View {
        if let vm = userListVM {
            UserListInspector(
                viewModel: vm,
                privateChats: handle?.privateChats,
                bannerID: UInt16(clamping: defaultBannerID),
                onSendMessage: { imRecipient = $0 },
                onStartPrivateChat: { user in
                    Task { await handle?.privateChats.startChat(with: user) }
                },
                onGetInfo: { infoRecipient = $0 },
                onEditAccount: { user in
                    Task {
                        // The roster only has nickname/socket; the account
                        // login comes from getUserInfo (field 105) — which
                        // itself needs the getUserInfo privilege, so a
                        // failed lookup ≠ "they're a guest".
                        do {
                            let login = try await vm.requestInfo(for: user.socket).accountLogin
                            if login.isEmpty {
                                errorPresenter?.present(
                                    title: String(localized: "Can't edit account"),
                                    message: String(localized: "\(user.nickname) is connected as a guest — there's no account to edit.")
                                )
                            } else {
                                await adminVM?.selectExisting(login: login)
                                selectedIdentifier = AdminFeature.identifier
                            }
                        } catch {
                            errorPresenter?.present(
                                title: String(localized: "Can't edit account"),
                                message: String(localized: "Couldn't look up \(user.nickname)'s account — you may not have permission to edit accounts.")
                            )
                        }
                    }
                },
                onDisconnect: { disconnectCandidate = $0 },
                onSetBlocked: { isBlocked, user in handle?.setBlocked(isBlocked, user: user) },
                blockedSockets: handle?.messageFilter.blockedSockets ?? [],
                ownSocket: handle?.messageFilter.ownSocket,
                canDisconnect: handle?.permits(.disconnectUsers) ?? true,
                canEditAccounts: handle?.permits(.modifyUser) ?? true,
                canStartChat: handle?.permits(.initiatePrivateChat) ?? true,
                fetchUserInfo: { user in try await vm.requestInfo(for: user.socket) }
            )
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func currentFeature() -> (any HeidrunFeature.Type)? {
        guard let selectedIdentifier else { return nil }
        return features.first(where: { $0.identifier == selectedIdentifier })
    }
}

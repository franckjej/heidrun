import CommonTools
import HeidrunCore
import HeidrunUI
import SwiftUI

/// The Chat tab: public chat plus the private rooms, with a switcher once
/// there is something to switch to.
public struct ChatRoomsView: View {
    private let publicChat: ChatViewModel
    private let rooms: PrivateChatRooms

    public init(publicChat: ChatViewModel, rooms: PrivateChatRooms) {
        self.publicChat = publicChat
        self.rooms = rooms
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !rooms.isEmpty {
                ChatRoomSwitcher(rooms: rooms)
            }
            ChatView(viewModel: rooms.selectedRoom?.viewModel ?? publicChat)
                // `ChatView` keeps its view model as state.
                .id(rooms.selectedRoom?.id)
        }
    }
}

struct ChatRoomSwitcher: View {
    let rooms: PrivateChatRooms

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.xsmall.rawValue) {
                publicEntry
                ForEach(rooms.rooms) { roomEntry($0) }
                ForEach(rooms.invitations) { invitationEntry($0) }
            }
        }
        .filledHeaderBox()
        .padding(.horizontal, .xsmall)
    }

    private var publicEntry: some View {
        entry(isSelected: rooms.selectedRoom == nil) {
            selectButton(
                String(localized: "Public Chat", bundle: .module),
                systemImage: "bubble.left",
                isSelected: rooms.selectedRoom == nil
            ) { rooms.selection = nil }
        }
    }

    private func roomEntry(_ room: PrivateChatRooms.Room) -> some View {
        let isSelected = rooms.selection == room.chat
        return entry(isSelected: isSelected) {
            selectButton(
                room.title,
                systemImage: "bubble.left.and.bubble.right",
                isSelected: isSelected,
                hasUnread: room.hasUnread
            ) { rooms.selection = room.chat }
            Button {
                Task { await rooms.leave(room.chat) }
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Leave Chat", bundle: .module))
            .accessibilityLabel(Text("Leave Chat", bundle: .module))
        }
    }

    private func invitationEntry(_ invitation: PrivateChatRooms.Invitation) -> some View {
        entry(isSelected: false) {
            Image(systemName: "envelope")
                .foregroundStyle(.secondary)
            Text("\(invitation.nickname) invites you", bundle: .module)
                .lineLimit(1)
            Button(String(localized: "Join", bundle: .module)) {
                Task { await rooms.accept(invitation) }
            }
            Button(String(localized: "Decline", bundle: .module)) {
                Task { await rooms.decline(invitation) }
            }
        }
        .controlSize(.small)
    }

    private func entry(isSelected: Bool, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: Spacing.xxsmall.rawValue, content: content)
            .font(.subheadline)
            .padding(.horizontal, .xsmall)
            .padding(.vertical, .xxxsmall)
            .background(
                isSelected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                in: RoundedRectangle(cornerRadius: .cornerMed, style: .continuous)
            )
    }

    private func selectButton(
        _ title: String,
        systemImage: String,
        isSelected: Bool,
        hasUnread: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Spacing.xxsmall.rawValue) {
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
                Text(verbatim: Self.shortened(title))
                    .lineLimit(1)
                if hasUnread {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                        .accessibilityLabel(Text("Unread", bundle: .module))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The row scrolls sideways, so nothing else limits a long topic.
    static func shortened(_ title: String, to limit: Int = 30) -> String {
        title.count > limit ? title.prefix(limit - 1) + "…" : title
    }
}

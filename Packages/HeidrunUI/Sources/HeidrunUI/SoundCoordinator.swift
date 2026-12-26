import Foundation
import HeidrunCore

/// Bridges a connection's event stream into `SoundPlayer` calls. One
/// coordinator per connected session, started and cancelled at connection
/// scope by `ConnectionHandle` so cues keep firing across module switches,
/// mirroring `UserListViewModel`.
@MainActor
public final class SoundCoordinator {
    private let events: AsyncStream<HotlineEvent>
    private let play: @MainActor (SoundCue) -> Void
    private var listenTask: Task<Void, Never>?

    public init(
        events: AsyncStream<HotlineEvent>,
        play: @escaping @MainActor (SoundCue) -> Void = { SoundPlayer.shared.play($0) }
    ) {
        self.events = events
        self.play = play
    }

    public func start() async {
        guard listenTask == nil else { return }
        listenTask = Task { [weak self, events] in
            for await event in events {
                if Task.isCancelled { break }
                self?.handle(event)
            }
        }
    }

    public func cancel() {
        listenTask?.cancel()
        listenTask = nil
    }

    private func handle(_ event: HotlineEvent) {
        switch event {
        case .chatReceived:
            play(.chatPost)
        case .privateChatInvited:
            play(.doorbell)
        case .newsPosted:
            play(.news)
        case .messageReceived, .broadcastReceived:
            play(.serverMessage)
        case .agreementReceived, .disconnected, .privateChatJoined,
             .privateChatLeft, .privateChatJoinRefused, .privateChatSubjectChanged,
             .transferQueueUpdated, .userChanged, .userLeft,
             .userListReceived, .userAccessReceived:
            break
        }
    }
}

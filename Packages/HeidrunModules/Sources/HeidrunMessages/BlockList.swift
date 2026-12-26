import Foundation
import Observation

/// Blocked nicknames per server. A nickname is the only thing about a
/// person that survives a reconnect.
@Observable
@MainActor
public final class BlockList {
    public struct Entry: Identifiable, Hashable, Sendable {
        public let serverKey: String
        public let nickname: String
        public var id: Self { self }
    }

    public static let storageKey = "Heidrun.blockedNicknamesByServer"

    /// Shared by too many people to be worth remembering.
    private static let commonNicknames: Set<String> = ["", "guest", "unnamed"]

    private var nicknamesByServer: [String: [String]]
    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        nicknamesByServer = defaults.dictionary(forKey: Self.storageKey) as? [String: [String]] ?? [:]
    }

    /// Sorted by server, then nickname.
    public var entries: [Entry] {
        nicknamesByServer.keys.sorted().flatMap { serverKey in
            (nicknamesByServer[serverKey] ?? [])
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                .map { Entry(serverKey: serverKey, nickname: $0) }
        }
    }

    public func contains(_ nickname: String, on serverKey: String) -> Bool {
        let wanted = Self.normalized(nickname)
        return nicknamesByServer[serverKey]?.contains { Self.normalized($0) == wanted } ?? false
    }

    static func remembers(_ nickname: String) -> Bool {
        !commonNicknames.contains(normalized(nickname))
    }

    /// Returns `false` for common nicknames, which are never saved.
    public func add(_ nickname: String, on serverKey: String) -> Bool {
        guard Self.remembers(nickname) else { return false }
        if !contains(nickname, on: serverKey) {
            let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
            nicknamesByServer[serverKey, default: []].append(trimmed)
            save()
        }
        return true
    }

    public func remove(_ nickname: String, on serverKey: String) {
        guard contains(nickname, on: serverKey) else { return }
        let unwanted = Self.normalized(nickname)
        let remaining = nicknamesByServer[serverKey]?.filter { Self.normalized($0) != unwanted } ?? []
        nicknamesByServer[serverKey] = remaining.isEmpty ? nil : remaining
        save()
    }

    /// Case and surrounding whitespace don't matter.
    static func normalized(_ nickname: String) -> String {
        nickname.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: .caseInsensitive, locale: nil)
    }

    private func save() {
        defaults.set(nicknamesByServer, forKey: Self.storageKey)
    }
}

import Foundation
import Testing
@testable import HeidrunMessages

@MainActor
@Suite("BlockList")
struct BlockListTests {
    private let suiteName = "BlockListTests.\(UUID().uuidString)"

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try body(defaults)
    }

    @Test("saves nicknames and loads them again")
    func persists() throws {
        try withDefaults { defaults in
            #expect(BlockList(defaults: defaults).add("Pest", on: "one:5500"))
            #expect(BlockList(defaults: defaults).contains("Pest", on: "one:5500"))
        }
    }

    @Test("servers are separate")
    func perServer() throws {
        try withDefaults { defaults in
            let list = BlockList(defaults: defaults)
            _ = list.add("Pest", on: "one:5500")
            #expect(!list.contains("Pest", on: "two:5500"))
        }
    }

    @Test("ignores case and surrounding whitespace, and keeps the first spelling")
    func normalizes() throws {
        try withDefaults { defaults in
            let list = BlockList(defaults: defaults)
            _ = list.add(" Pest ", on: "one:5500")
            #expect(list.add("PEST", on: "one:5500"))
            #expect(list.contains("pest", on: "one:5500"))
            #expect(list.entries.map(\.nickname) == ["Pest"])
        }
    }

    @Test("common nicknames are never saved", arguments: ["", "  ", "Guest", "unnamed"])
    func rejectsCommonNicknames(nickname: String) throws {
        try withDefaults { defaults in
            let list = BlockList(defaults: defaults)
            #expect(!list.add(nickname, on: "one:5500"))
            #expect(list.entries.isEmpty)
        }
    }

    @Test("removing the last nickname leaves nothing behind")
    func removes() throws {
        try withDefaults { defaults in
            let list = BlockList(defaults: defaults)
            _ = list.add("Pest", on: "one:5500")
            list.remove("pest", on: "one:5500")
            #expect(list.entries.isEmpty)
            #expect(BlockList(defaults: defaults).entries.isEmpty)
        }
    }

    @Test("entries are sorted by server, then nickname")
    func sortsEntries() throws {
        try withDefaults { defaults in
            let list = BlockList(defaults: defaults)
            _ = list.add("Zoe", on: "a:5500")
            _ = list.add("Pest", on: "b:5500")
            _ = list.add("adam", on: "a:5500")
            #expect(list.entries.map(\.nickname) == ["adam", "Zoe", "Pest"])
        }
    }
}

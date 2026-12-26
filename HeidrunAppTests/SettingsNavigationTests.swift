import AppKit
import Foundation
import Testing
@testable import Heidrun

@MainActor
@Suite("SettingsNavigation")
struct SettingsNavigationTests {
    private func makeDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "SettingsNavigationTests.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suiteName)), suiteName)
    }

    @Test("opens on General when nothing is stored")
    func startsOnGeneral() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        #expect(SettingsNavigation(defaults: defaults).selection == .general)
    }

    @Test("restores the stored pane")
    func restoresStoredPane() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        SettingsNavigation(defaults: defaults).selection = .sounds
        #expect(SettingsNavigation(defaults: defaults).selection == .sounds)
    }

    @Test("an unknown stored pane falls back to General")
    func unknownPaneFallsBack() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("removed-pane", forKey: AppStorageKeys.settingsSelectedPane)
        #expect(SettingsNavigation(defaults: defaults).selection == .general)
    }

    @Test("reports a change once, not a re-selection")
    func reportsChanges() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let navigation = SettingsNavigation(defaults: defaults)
        var reported: [SettingsPane] = []
        navigation.onSelectionChange = { reported.append($0) }
        navigation.selection = .chatNews
        navigation.selection = .chatNews
        #expect(reported == [.chatNews])
    }

    @Test("every pane has a title, a summary and a real symbol", arguments: SettingsPane.allCases)
    func paneIsComplete(pane: SettingsPane) {
        #expect(!pane.title.isEmpty)
        #expect(!pane.summary.isEmpty)
        #expect(NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil) != nil)
    }
}

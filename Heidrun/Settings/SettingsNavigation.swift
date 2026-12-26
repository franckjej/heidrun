import Foundation
import Observation

/// Which Settings pane shows. Shared by the sidebar, the pane and the window title.
@MainActor
@Observable
final class SettingsNavigation {
    var selection: SettingsPane {
        didSet {
            guard selection != oldValue else { return }
            defaults.set(selection.rawValue, forKey: AppStorageKeys.settingsSelectedPane)
            onSelectionChange?(selection)
        }
    }

    @ObservationIgnored var onSelectionChange: ((SettingsPane) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDataEnvironment.defaults) {
        self.defaults = defaults
        let stored = defaults.string(forKey: AppStorageKeys.settingsSelectedPane)
        selection = stored.flatMap(SettingsPane.init(rawValue:)) ?? .general
    }
}

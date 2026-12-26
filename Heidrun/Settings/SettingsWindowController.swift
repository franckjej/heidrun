import AppKit
import SwiftUI

/// Opens the one Settings window: an AppKit sidebar beside the SwiftUI panes.
/// Not a SwiftUI `Settings` scene: `NavigationSplitView` there ignores the
/// sidebar's column widths.
@MainActor
enum SettingsWindowController {
    private static var window: NSWindow?
    private static var navigation: SettingsNavigation?
    private static let toolbarDelegate = SettingsToolbarDelegate()

    private static let autosaveName = "HeidrunSettingsWindow"
    private static let sidebarWidth: CGFloat = 220
    private static let sidebarMaximumWidth: CGFloat = 280

    /// Opens or raises the window; `nil` keeps the pane it was left on.
    static func open(_ pane: SettingsPane? = nil) {
        let window = window ?? makeWindow()
        if let pane { navigation?.selection = pane }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private static func makeWindow() -> NSWindow {
        let navigation = SettingsNavigation()
        let window = NSWindow(contentViewController: splitController(navigation: navigation))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = navigation.selection.title
        window.setContentSize(NSSize(width: 880, height: 640))
        window.contentMinSize = NSSize(width: 760, height: 480)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        // Never a tab of a server window under "Prefer tabs: Always".
        window.tabbingMode = .disallowed
        window.collectionBehavior.insert(.fullScreenNone)

        let toolbar = NSToolbar(identifier: "HeidrunSettingsToolbar")
        toolbar.delegate = toolbarDelegate
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        if !window.setFrameUsingName(autosaveName) { window.center() }
        window.setFrameAutosaveName(autosaveName)

        navigation.onSelectionChange = { [weak window] pane in
            window?.title = pane.title
        }
        self.window = window
        self.navigation = navigation
        return window
    }

    private static func splitController(navigation: SettingsNavigation) -> NSSplitViewController {
        let sidebar = NSHostingController(rootView: SettingsSidebar(navigation: navigation))
        sidebar.sizingOptions = []
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = sidebarWidth
        sidebarItem.maximumThickness = sidebarMaximumWidth
        // No toggle exists, so a collapsed sidebar could not be brought back.
        sidebarItem.canCollapse = false

        let pane = NSHostingController(rootView: SettingsPaneView(navigation: navigation))
        pane.sizingOptions = []
        let paneItem = NSSplitViewItem(viewController: pane)
        paneItem.canCollapse = false

        let controller = NSSplitViewController()
        controller.addSplitViewItem(sidebarItem)
        controller.addSplitViewItem(paneItem)
        controller.splitView.dividerStyle = .thin
        controller.splitView.autosaveName = "HeidrunSettingsSplit"
        return controller
    }
}

/// Only the tracking separator: it puts the title over the pane.
@MainActor
private final class SettingsToolbarDelegate: NSObject, NSToolbarDelegate {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebarTrackingSeparator]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebarTrackingSeparator]
    }

    /// AppKit rejects the delegate without this; the separator is its own item.
    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        nil
    }
}

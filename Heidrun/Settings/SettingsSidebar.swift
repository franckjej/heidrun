import AppKit
import CommonTools
import SwiftUI

struct SettingsSidebar: View {
    let navigation: SettingsNavigation

    var body: some View {
        SettingsSidebarTable(navigation: navigation, selection: navigation.selection)
    }
}

/// An `NSTableView`, not a `List`: the row is taller than the selection it
/// draws, and an empty selection is impossible.
private struct SettingsSidebarTable: NSViewRepresentable {
    let navigation: SettingsNavigation
    let selection: SettingsPane

    func makeCoordinator() -> Coordinator {
        Coordinator(navigation: navigation)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let tableView = NSTableView()
        tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SettingsPane")))
        tableView.headerView = nil
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.intercellSpacing = .zero
        tableView.rowHeight = SettingsSidebarRowView.selectionHeight + Spacing.xxsmall.rawValue
        tableView.allowsMultipleSelection = false
        tableView.focusRingType = .none
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.dataSource = context.coordinator
        tableView.delegate = context.coordinator
        tableView.reloadData()
        context.coordinator.select(selection, in: tableView)
        tableView.allowsEmptySelection = false

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let tableView = scrollView.documentView as? NSTableView else { return }
        context.coordinator.select(selection, in: tableView)
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        private let navigation: SettingsNavigation
        private let panes = SettingsPane.allCases
        /// True while the table follows the model, so it doesn't write back.
        private var isSyncing = false

        init(navigation: SettingsNavigation) {
            self.navigation = navigation
        }

        func select(_ pane: SettingsPane, in tableView: NSTableView) {
            guard let row = panes.firstIndex(of: pane), tableView.selectedRow != row else { return }
            isSyncing = true
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            isSyncing = false
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            panes.count
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            SettingsSidebarRowView()
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let pane = panes[row]
            let cell = SettingsSidebarCell(rootView: SettingsSidebarLabel(pane: pane, navigation: navigation))
            cell.toolTip = pane.summary
            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncing,
                  let tableView = notification.object as? NSTableView,
                  panes.indices.contains(tableView.selectedRow) else { return }
            navigation.selection = panes[tableView.selectedRow]
        }
    }
}

/// Draws the selection inset, so the row's extra height is air around it.
private final class SettingsSidebarRowView: NSTableRowView {
    static let selectionHeight: CGFloat = 33

    override var isEmphasized: Bool {
        didSet { needsDisplay = true }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let rect = bounds.insetBy(
            dx: Spacing.xsmall.rawValue,
            dy: (bounds.height - Self.selectionHeight) / 2
        )
        // By key window, not first responder: the colour stays while typing in the pane.
        let color: NSColor = window?.isKeyWindow == true
            ? .controlAccentColor
            : .unemphasizedSelectedContentBackgroundColor
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: .cornerHigh, yRadius: .cornerHigh).fill()
    }
}

/// Clicks go to the table, which selects the row.
private final class SettingsSidebarCell: NSHostingView<SettingsSidebarLabel> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

private struct SettingsSidebarLabel: View {
    let pane: SettingsPane
    let navigation: SettingsNavigation
    @Environment(\.controlActiveState) private var activeState

    private var isSelected: Bool {
        navigation.selection == pane
    }

    var body: some View {
        HStack(spacing: Spacing.xsmall.rawValue) {
            SettingsIcon(symbol: pane.symbol, tint: pane.tint)
                // Rendered apart, or the sidebar material tints the glyph.
                .drawingGroup()
            Text(verbatim: pane.title)
                .fontWeight(isSelected ? .semibold : .regular)
                .foregroundStyle(isSelected && activeState != .inactive ? Color.white : Color.primary)
                .lineLimit(1)
        }
        .padding(.leading, .small)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

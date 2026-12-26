import SwiftUI
import AppKit
import HeidrunCore
import HeidrunFiles
import HeidrunNews
import CommonTools

/// Per-cell View structs for the transfers table. Each owns its own
/// body, so reading `row.handle.filesVM.transfers[...]` from inside
/// subscribes only this cell to the @Observable invalidation —
/// instead of leaking the subscription up into `TaskManagerView`'s
/// body, which would rebuild the whole Table on every byte and clear
/// the user's row selection. The `liveState` helper falls back to the
/// snapshot's captured state during the brief window after a transfer
/// is removed from `filesVM` but before the refresh tick drops it
/// from `aggregatedSnapshot`.

@MainActor
private func cellLiveState(_ row: FileTransferRow) -> FilesViewModel.TransferState {
    row.handle.filesVM.transfers[row.state.handle.transferID] ?? row.state
}

private func cellProgressText(_ state: FilesViewModel.TransferState) -> String {
    let done = ByteCountFormatter.string(fromByteCount: Int64(state.bytesWritten), countStyle: .file)
    let total = ByteCountFormatter.string(fromByteCount: Int64(state.totalSize), countStyle: .file)
    return "\(done) / \(total)"
}

private func cellFormatSpeed(_ bytesPerSec: Double) -> String {
    guard bytesPerSec > 0 else { return "—" }
    let formatted = ByteCountFormatter.string(
        fromByteCount: Int64(bytesPerSec),
        countStyle: .file
    )
    return "\(formatted)/s"
}

/// Footer that shows aggregate up/down byte-rate totals. Lives as its
/// own View so the periodic `@State` refresh stays scoped to this
/// sub-view — the same write inside `TaskManagerView`'s body
/// invalidated the parent every 500ms during a transfer, rebuilt the
/// Tables, and dropped row selection mid-click.
struct TransferSpeedsFooter: View {
    let connections: ActiveConnections
    @State private var totalSpeeds: (down: Double, up: Double) = (0, 0)

    var body: some View {
        HStack(spacing: Spacing.xsmall.rawValue) {
            speedBadge(
                glyph: "arrow.down",
                rate: totalSpeeds.down,
                tint: .accentColor
            )
            speedBadge(
                glyph: "arrow.up",
                rate: totalSpeeds.up,
                tint: .orange
            )
        }
        .task { await refreshLoop() }
    }

    private func speedBadge(glyph: String, rate: Double, tint: Color) -> some View {
        HStack(spacing: Spacing.xxsmall.rawValue) {
            Image(systemName: glyph)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
            Text(cellFormatSpeed(rate))
                .font(.caption.monospacedDigit())
                .foregroundStyle(rate > 0 ? .primary : .secondary)
        }
        .padding(.horizontal, .xsmall)
        .padding(.vertical, .xxxsmall)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(rate > 0 ? 0.15 : 0.07))
        )
    }

    private func refreshLoop() async {
        while !Task.isCancelled {
            let speeds = currentSpeeds()
            if speeds.down != totalSpeeds.down || speeds.up != totalSpeeds.up {
                totalSpeeds = speeds
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    private func currentSpeeds() -> (down: Double, up: Double) {
        var down = 0.0
        var up = 0.0
        for handle in connections.connections {
            for state in handle.filesVM.transfers.values where state.status == .running {
                switch state.direction {
                case .download:
                    down += state.speedBytesPerSec
                case .upload:
                    up += state.speedBytesPerSec
                }
            }
        }
        return (down, up)
    }
}

struct TransferFileCell: View {
    let row: FileTransferRow
    var body: some View {
        let state = cellLiveState(row)
        HStack(spacing: Spacing.xsmall.rawValue) {
            Image(systemName: state.direction == .download
                  ? "arrow.down.circle.fill"
                  : "arrow.up.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(transferTint(for: state))
                .font(.title3)
            Text(state.displayName)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

struct TransferProgressCell: View {
    let row: FileTransferRow
    var body: some View {
        let state = cellLiveState(row)
        VStack(alignment: .leading, spacing: Spacing.tiny.rawValue) {
            ProgressView(value: state.fraction)
                .progressViewStyle(.linear)
                .tint(transferTint(for: state))
            Text(cellProgressText(state))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}

struct TransferSpeedCell: View {
    let row: FileTransferRow
    var body: some View {
        let state = cellLiveState(row)
        Text(state.status == .running ? cellFormatSpeed(state.speedBytesPerSec) : "—")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }
}

struct TransferStatusCell: View {
    let row: FileTransferRow
    var body: some View {
        let state = cellLiveState(row)
        switch state.status {
        case .running where state.isWaitingToRetry:
            statusPill(
                "Retrying (\(state.retryAttempt) of \(FilesViewModel.maxDownloadRetries))…",
                systemImage: "arrow.clockwise",
                tint: .orange
            )
        case .running:
            statusPill(
                "Running",
                systemImage: "ellipsis",
                tint: state.direction == .download ? Color.accentColor : Color.orange
            )
        case .completed:
            statusPill("Done", systemImage: "checkmark", tint: .green)
        case .failed(let message):
            statusPill("Failed", systemImage: "exclamationmark.triangle.fill", tint: .red)
                .help(message)
        }
    }

    private func statusPill(_ title: LocalizedStringKey, systemImage: String, tint: Color) -> some View {
        TransferStatusPill(title: title, systemImage: systemImage, tint: tint)
    }
}

/// Running / Done / Failed capsule shared by file and news rows.
struct TransferStatusPill: View {
    let title: LocalizedStringKey
    let systemImage: String
    let tint: Color

    var body: some View {
        Label(title, systemImage: systemImage)
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, .xsmall)
            .padding(.vertical, .tiny)
            .background(
                Capsule(style: .continuous)
                    .fill(tint.opacity(0.15))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(tint.opacity(0.35), lineWidth: 0.5)
            )
    }
}

/// Direction + status → accent colour. Matches the per-server
/// TransferTile palette so the visual language is consistent across
/// the file-pane drawer and the all-servers Task Manager.
@MainActor
private func transferTint(for state: FilesViewModel.TransferState) -> Color {
    switch state.status {
    case .running:
        return state.direction == .download ? .accentColor : .orange
    case .completed:
        return .green
    case .failed:
        return .red
    }
}

struct TransferActionsCell: View {
    let row: FileTransferRow
    let onRemove: () -> Void
    var body: some View {
        let state = cellLiveState(row)
        HStack(spacing: 4) {
            switch state.status {
            case .running:
                Button {
                    Task { await row.handle.filesVM.cancel(state.handle) }
                } label: {
                    Image(systemName: "xmark.circle")
                }
                .buttonStyle(.borderless)
                .help("Cancel")
            case .failed:
                if state.direction == .download, state.sourceFile != nil {
                    Button {
                        Task { await row.handle.filesVM.resume(state) }
                    } label: {
                        Image(systemName: "arrow.clockwise.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Resume")
                }
                Button {
                    onRemove()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Remove")
            case .completed:
                if let url = state.destination {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.borderless)
                    .help("Show in Finder")
                }
                Button {
                    onRemove()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Remove")
            }
        }
    }
}

/// One transfers-table row: a file transfer or a connection's
/// first-open news download.
struct AggregatedTransfer: Identifiable, Hashable {
    enum Kind {
        case file(FilesViewModel.TransferState)
        case news(NewsDownload)
    }

    let handle: ConnectionHandle
    let kind: Kind
    /// Status captured at snapshot time, so toolbar checks don't
    /// subscribe the body to live state.
    let isRunning: Bool
    let statusKey: String

    init(handle: ConnectionHandle, state: FilesViewModel.TransferState) {
        self.handle = handle
        self.kind = .file(state)
        self.isRunning = state.status == .running
        self.statusKey = "\(state.status)"
    }

    @MainActor
    init(handle: ConnectionHandle, download: NewsDownload) {
        self.handle = handle
        self.kind = .news(download)
        self.isRunning = download.status == .running
        self.statusKey = "\(download.status)"
    }

    var id: String {
        switch kind {
        case .file(let state):
            "\(handle.id)/\(state.id)"
        case .news(let download):
            "\(handle.id)/news/\(download.id)"
        }
    }

    var fileRow: FileTransferRow? {
        guard case .file(let state) = kind else { return nil }
        return FileTransferRow(handle: handle, state: state)
    }

    /// Identity-only equality: byte/status ticks must not churn
    /// `aggregatedSnapshot` and reload the `NSTableView` (dropping the
    /// user's selection). Cells read live state themselves.
    static func == (lhs: AggregatedTransfer, rhs: AggregatedTransfer) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Pairs a `ConnectionHandle` with one of its file transfer states so
/// the cells can read live state.
struct FileTransferRow {
    let handle: ConnectionHandle
    let state: FilesViewModel.TransferState
}

// MARK: - Connection cells

/// Running file transfers + news download. Own struct so the live read
/// subscribes only this cell — a body-level `@State` count left the
/// Table row stale until it was re-selected.
struct ConnectionTransfersCell: View {
    let handle: ConnectionHandle

    var body: some View {
        let fileCount = handle.filesVM.transfers.values.count { $0.status == .running }
        let newsCount = handle.newsThreadedVM.download?.status == .running ? 1 : 0
        Text(verbatim: (fileCount + newsCount).formatted(.number.grouping(.never)))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

// MARK: - Connection uptime cells

/// Connect time; adds the date once the session spans midnight.
struct ConnectionSinceCell: View {
    let handle: ConnectionHandle

    var body: some View {
        let connectedAt = handle.connectedAt
        let isToday = Calendar.current.isDateInToday(connectedAt)
        Text(connectedAt.formatted(date: isToday ? .omitted : .abbreviated, time: .shortened))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .help(connectedAt.formatted(date: .complete, time: .standard))
    }
}

/// Ticks once a second while live; frozen after a drop. Own struct so
/// the timeline only redraws this cell, not the Table.
struct ConnectionDurationCell: View {
    let handle: ConnectionHandle

    var body: some View {
        if handle.isLive {
            TimelineView(.periodic(from: handle.connectedAt, by: 1)) { context in
                durationText(handle.connectionDuration(at: context.date))
            }
        } else {
            durationText(handle.connectionDuration())
        }
    }

    private func durationText(_ interval: TimeInterval) -> some View {
        Text(verbatim: Duration.seconds(Int(interval)).formatted(.time(pattern: .hourMinuteSecond)))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

// MARK: - News download cells

struct NewsDownloadNameCell: View {
    let download: NewsDownload
    var body: some View {
        HStack(spacing: Spacing.xsmall.rawValue) {
            Image(systemName: "newspaper")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(newsTint(for: download.status))
                .font(.title3)
            Text("News")
                .lineLimit(1)
        }
    }
}

struct NewsDownloadProgressCell: View {
    let download: NewsDownload
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tiny.rawValue) {
            if let fraction = download.fraction {
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .tint(newsTint(for: download.status))
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
            }
            Text(download.caption)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

struct NewsDownloadStatusCell: View {
    let download: NewsDownload
    var body: some View {
        switch download.status {
        case .running:
            TransferStatusPill(title: "Running", systemImage: "ellipsis", tint: .accentColor)
        case .completed:
            TransferStatusPill(title: "Done", systemImage: "checkmark", tint: .green)
        case .failed(let message):
            TransferStatusPill(title: "Failed", systemImage: "exclamationmark.triangle.fill", tint: .red)
                .help(message)
        }
    }
}

struct NewsDownloadActionsCell: View {
    let download: NewsDownload
    let onRemove: () -> Void
    var body: some View {
        HStack(spacing: 4) {
            if download.status == .running {
                Button {
                    download.cancel()
                } label: {
                    Image(systemName: "xmark.circle")
                }
                .buttonStyle(.borderless)
                .help("Cancel")
            } else {
                Button {
                    onRemove()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Remove")
            }
        }
    }
}

private func newsTint(for status: NewsDownload.Status) -> Color {
    switch status {
    case .running:
        .accentColor
    case .completed:
        .green
    case .failed:
        .red
    }
}

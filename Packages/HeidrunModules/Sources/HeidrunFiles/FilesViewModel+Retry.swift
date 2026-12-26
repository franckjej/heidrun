import Foundation
import HeidrunCore
import Network

/// Automatic resume of dropped single-file downloads.
extension FilesViewModel {
    nonisolated public static let maxDownloadRetries = 3
    nonisolated static let downloadRetryDelay: Duration = .seconds(5)

    /// A local disk problem; retrying the transfer wouldn't help.
    struct LocalFileError: Error {
        let underlying: any Error
    }

    /// Only a dropped connection qualifies. Partials over 4 GiB don't: the
    /// resume request carries a 32-bit offset.
    nonisolated static func isRetryable(
        _ error: any Error,
        attempt: Int,
        partialSize: UInt64,
        expectedSize: UInt64
    ) -> Bool {
        guard attempt < maxDownloadRetries,
              partialSize < expectedSize,
              partialSize <= UInt64(UInt32.max) else { return false }
        if error is NWError { return true }
        switch error as? HotlineError {
        case .notConnected?, .timedOut?:
            return true
        default:
            return false
        }
    }

    /// Runs inside the transfer's drain task, so `cancel(_:)` ends the wait too.
    func retryOrFail(_ error: any Error, transferID: UInt32, urls: PartialDownloadURL) async {
        guard !Task.isCancelled,
              let state = transfers[transferID],
              let entry = state.sourceFile else { return }

        guard !downloadRetriesStopped,
              retriesFailedDownloads(),
              Self.isRetryable(
                  error,
                  attempt: state.retryAttempt,
                  partialSize: Self.partialSize(at: urls.partial),
                  expectedSize: UInt64(entry.size)
              ) else {
            let cause = (error as? LocalFileError)?.underlying ?? error
            updateTransfer(id: transferID) { state in
                state.isWaitingToRetry = false
                state.status = .failed(String(describing: cause))
            }
            return
        }

        updateTransfer(id: transferID) { state in
            state.retryAttempt += 1
            state.isWaitingToRetry = true
            state.samples = []
        }
        do {
            try await retrySleep(Self.downloadRetryDelay)
        } catch {
            return
        }
        guard !Task.isCancelled, transfers[transferID] != nil else { return }
        await downloadInternal(entry, at: state.sourcePath, mode: .resume, retrying: transferID)
    }

    /// The server connection is gone: nothing left to resume from.
    public func stopDownloadRetries() {
        downloadRetriesStopped = true
        for (transferID, state) in transfers where state.isWaitingToRetry {
            drainTasks.removeValue(forKey: transferID)?.cancel()
            updateTransfer(id: transferID) { state in
                state.isWaitingToRetry = false
                state.status = .failed("Connection lost.")
            }
        }
    }
}

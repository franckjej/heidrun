import Foundation
import Testing
@testable import HeidrunFiles
import HeidrunCore

@MainActor
@Suite("Download retry")
struct DownloadRetryTests {
    /// What the server does on each successive download request.
    private enum Step: Sendable {
        case drop(after: String)
        case finish(String)
        case refuse
    }

    private actor RequestLog {
        private(set) var offsets: [UInt64] = []

        func record(_ offset: UInt64) -> Int {
            offsets.append(offset)
            return offsets.count
        }
    }

    private struct Fixture {
        let viewModel: FilesViewModel
        let log: RequestLog
        let folder: URL
    }

    private func makeFixture(
        _ steps: [Step],
        enabled: Bool = true,
        retrySleep: @escaping @Sendable (Duration) async throws -> Void = { _ in },
        present: @escaping @MainActor (Error) -> Void = { _ in }
    ) throws -> Fixture {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("DownloadRetryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = RequestLog()
        let viewModel = makeViewModel(
            beginDownload: { _, _, offset in
                let request = await log.record(offset)
                if case .refuse = steps[request - 1] {
                    throw HotlineError.serverError(id: 1, message: "no")
                }
                return TransferHandle(transferID: UInt32(request), totalSize: 8)
            },
            downloadBytes: { handle in
                AsyncThrowingStream { continuation in
                    switch steps[Int(handle.transferID) - 1] {
                    case .drop(let text):
                        if !text.isEmpty { continuation.yield(Data(text.utf8)) }
                        continuation.finish(throwing: HotlineError.notConnected)
                    case .finish(let text):
                        continuation.yield(Data(text.utf8))
                        continuation.finish()
                    case .refuse:
                        continuation.finish()
                    }
                }
            },
            downloadFolder: { folder },
            retriesFailedDownloads: { enabled },
            retrySleep: retrySleep,
            present: present
        )
        return Fixture(viewModel: viewModel, log: log, folder: folder)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition())
    }

    private func onlyState(_ viewModel: FilesViewModel) -> FilesViewModel.TransferState? {
        viewModel.transfers.count == 1 ? viewModel.transfers.values.first : nil
    }

    private func hasFailed(_ viewModel: FilesViewModel) -> Bool {
        if case .failed = onlyState(viewModel)?.status { return true }
        return false
    }

    private let file = RemoteFile(name: "movie.mov", size: 8)

    @Test("resumes a dropped download at the partial's size")
    func resumesAtOffset() async throws {
        let fixture = try makeFixture([.drop(after: "abcd"), .finish("efgh")])
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        await fixture.viewModel.download(file)
        try await waitUntil { onlyState(fixture.viewModel)?.status == .completed }
        #expect(await fixture.log.offsets == [0, 4])
        let saved = try Data(contentsOf: fixture.folder.appendingPathComponent("movie.mov"))
        #expect(saved == Data("abcdefgh".utf8))
    }

    @Test("gives up after three retries")
    func stopsAfterThreeRetries() async throws {
        let fixture = try makeFixture(Array(repeating: .drop(after: ""), count: 4))
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        await fixture.viewModel.download(file)
        try await waitUntil { hasFailed(fixture.viewModel) }
        #expect(await fixture.log.offsets.count == 4)
    }

    @Test("does nothing when the setting is off")
    func offMeansNoRetry() async throws {
        let fixture = try makeFixture([.drop(after: "ab")], enabled: false)
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        await fixture.viewModel.download(file)
        try await waitUntil { hasFailed(fixture.viewModel) }
        #expect(await fixture.log.offsets == [0])
    }

    @Test("a server refusal ends the retries without an alert")
    func refusalStops() async throws {
        var alerts = 0
        let fixture = try makeFixture([.drop(after: "ab"), .refuse], present: { _ in alerts += 1 })
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        await fixture.viewModel.download(file)
        try await waitUntil { hasFailed(fixture.viewModel) }
        #expect(await fixture.log.offsets == [0, 2])
        #expect(alerts == 0)
    }

    @Test("cancelling during the wait removes the row and stops")
    func cancelDuringWait() async throws {
        let fixture = try makeFixture(
            [.drop(after: "ab")],
            retrySleep: { _ in try await Task.sleep(for: .seconds(60)) }
        )
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        await fixture.viewModel.download(file)
        try await waitUntil { onlyState(fixture.viewModel)?.isWaitingToRetry == true }
        let state = try #require(onlyState(fixture.viewModel))
        #expect(state.status == .running)
        #expect(state.retryAttempt == 1)
        await fixture.viewModel.cancel(state.handle)
        try await Task.sleep(for: .milliseconds(50))
        #expect(fixture.viewModel.transfers.isEmpty)
        #expect(await fixture.log.offsets == [0])
    }

    @Test("losing the server connection fails a waiting download")
    func stopFailsWaitingRow() async throws {
        let fixture = try makeFixture(
            [.drop(after: "ab")],
            retrySleep: { _ in try await Task.sleep(for: .seconds(60)) }
        )
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        await fixture.viewModel.download(file)
        try await waitUntil { onlyState(fixture.viewModel)?.isWaitingToRetry == true }
        fixture.viewModel.stopDownloadRetries()
        #expect(hasFailed(fixture.viewModel))
        #expect(await fixture.log.offsets == [0])
    }

    @Test("Replace that drops before the first byte restarts at 0, not at the old file's size")
    func replaceIgnoresOldFile() async throws {
        let fixture = try makeFixture([.drop(after: ""), .finish("abcdefgh")])
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let target = fixture.folder.appendingPathComponent("movie.mov")
        try Data("old".utf8).write(to: target)
        await fixture.viewModel.download(file, mode: .fresh)
        try await waitUntil { onlyState(fixture.viewModel)?.status == .completed }
        #expect(await fixture.log.offsets == [0, 0])
        #expect(try Data(contentsOf: target) == Data("abcdefgh".utf8))
    }

    @Test("a manual resume over 4 GiB asks for the full 64-bit offset")
    func resumesBeyondFourGiB() async throws {
        let fixture = try makeFixture([.finish("")])
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let offset: UInt64 = 0x1_0001_0000
        let partial = fixture.folder.appendingPathComponent("movie.mov.heidrunpart")
        try Data().write(to: partial)
        let sparse = try FileHandle(forWritingTo: partial)
        try sparse.truncate(atOffset: offset)
        try sparse.close()
        await fixture.viewModel.download(RemoteFile(name: "movie.mov", size: offset + 8), mode: .resume)
        #expect(await fixture.log.offsets == [offset])
    }

    @Test("full-size partials are not retried, over-4-GiB ones are")
    func sizeLimits() {
        let fourGiB = UInt64(UInt32.max)
        func retryable(partial: UInt64, expected: UInt64) -> Bool {
            FilesViewModel.isRetryable(
                HotlineError.notConnected, attempt: 0, partialSize: partial, expectedSize: expected
            )
        }
        #expect(retryable(partial: 10, expected: 20))
        #expect(!retryable(partial: 20, expected: 20))
        #expect(retryable(partial: fourGiB, expected: fourGiB * 2))
        #expect(retryable(partial: fourGiB + 1, expected: fourGiB * 2))
    }

    @Test("only dropped connections are retried")
    func errorKinds() {
        func retryable(_ error: any Error) -> Bool {
            FilesViewModel.isRetryable(error, attempt: 0, partialSize: 1, expectedSize: 2)
        }
        #expect(retryable(HotlineError.timedOut))
        #expect(!retryable(HotlineError.serverError(id: 1, message: nil)))
        #expect(!retryable(HotlineError.cancelled))
        #expect(!retryable(CocoaError(.fileWriteOutOfSpace)))
    }
}

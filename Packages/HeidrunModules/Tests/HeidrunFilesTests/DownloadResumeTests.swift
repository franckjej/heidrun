import Foundation
import Testing
@testable import HeidrunFiles
import HeidrunCore

/// Resume against a server that sends from the requested offset.
@MainActor
@Suite("Download resume")
struct DownloadResumeTests {
    private let file = RemoteFile(name: "movie.mov", size: 8)

    private func makeFolder(finished: String? = nil, partial: String? = nil) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("DownloadResumeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try finished.map { try Data($0.utf8).write(to: folder.appendingPathComponent("movie.mov")) }
        try partial.map { try Data($0.utf8).write(to: folder.appendingPathComponent("movie.mov.heidrunpart")) }
        return folder
    }

    /// Resumes once and waits for the transfer to end.
    private func resume(in folder: URL) async throws -> FilesViewModel.TransferStatus? {
        let viewModel = makeViewModel(
            beginDownload: { _, _, offset in
                TransferHandle(transferID: UInt32(offset) + 1, totalSize: 8 - offset)
            },
            downloadBytes: { handle in
                AsyncThrowingStream { continuation in
                    continuation.yield(Data("ABCDEFGH".utf8).dropFirst(Int(handle.transferID) - 1))
                    continuation.finish()
                }
            },
            downloadFolder: { folder }
        )
        await viewModel.download(file, mode: .resume)
        for _ in 0..<500 where viewModel.transfers.values.first?.status == .running {
            try await Task.sleep(for: .milliseconds(10))
        }
        return viewModel.transfers.values.first?.status
    }

    private func contents(_ folder: URL, _ name: String = "movie.mov") -> String? {
        try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
    }

    @Test("a partial continues where it stopped")
    func continuesPartial() async throws {
        let folder = try makeFolder(partial: "ABC")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try await resume(in: folder) == .completed)
        #expect(contents(folder) == "ABCDEFGH")
    }

    @Test("a shorter finished file without a partial downloads afresh")
    func shorterFinishedFile() async throws {
        let folder = try makeFolder(finished: "old!")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try await resume(in: folder) == .completed)
        #expect(contents(folder) == "ABCDEFGH")
        #expect(contents(folder, "movie.mov.heidrunpart") == nil)
        _ = try await resume(in: folder)
        #expect(contents(folder) == "ABCDEFGH")
    }

    @Test("an empty partial beside an old finished file starts at 0")
    func emptyPartial() async throws {
        let folder = try makeFolder(finished: "old!", partial: "")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try await resume(in: folder) == .completed)
        #expect(contents(folder) == "ABCDEFGH")
    }

    @Test("a complete finished file is left alone")
    func completeFinishedFile() async throws {
        let folder = try makeFolder(finished: "complete")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try await resume(in: folder) == nil)
        #expect(contents(folder) == "complete")
    }
}

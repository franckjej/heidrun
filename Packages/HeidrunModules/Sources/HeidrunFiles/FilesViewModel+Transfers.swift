import Foundation
import HeidrunCore
import HeidrunUI

/// Transfer machinery for `FilesViewModel`: downloads (with resume),
/// single-file uploads, recursive folder uploads, and the drain tasks
/// that keep the transfer drawer in sync with bytes on the wire.
extension FilesViewModel {
    public enum DownloadMode: Sendable {
        case fresh
        /// Use the `.heidrunpart` size as `dataForkOffset`; new bytes
        /// append. No partial → equivalent to `.fresh`, unless the file
        /// is already complete.
        case resume
    }

    /// How to handle a folder download when a local folder of the same
    /// name already exists.
    public enum FolderDownloadMode: Sendable {
        /// Delete the existing local folder first, then download fresh.
        case replace
        /// Keep existing files, resume partials, add the rest.
        case merge
    }

    // MARK: - Downloads

    /// True when a file with `entry.name` already exists at the download
    /// folder — drives the Replace / Resume / Cancel prompt.
    public func localFileExists(for entry: RemoteFile) -> Bool {
        let folder = downloadFolderURL()
        let started = folder.startAccessingSecurityScopedResource()
        defer { if started { folder.stopAccessingSecurityScopedResource() } }
        let urls = PartialDownloadURL(finalDestination: folder.appendingPathComponent(entry.name))
        let fileManager = FileManager.default
        return fileManager.fileExists(atPath: urls.partial.path)
            || fileManager.fileExists(atPath: urls.final.path)
    }

    /// Start a download, automatically resuming if a partial with the
    /// same name exists. Resume is the RFLT protocol intent: skip
    /// `dataForkOffset` bytes off the data fork; locally we open for
    /// appending so new bytes land after what's on disk. A partial as
    /// large or larger than `entry.size` is treated as already complete.
    public func download(_ entry: RemoteFile, mode: DownloadMode = .resume) async {
        await downloadInternal(entry, at: currentPath, mode: mode)
    }

    /// Re-issue from where the partial on disk left off. TaskManager's
    /// Resume button.
    public func resume(_ state: TransferState) async {
        guard state.direction == .download,
              let entry = state.sourceFile else { return }
        transfers.removeValue(forKey: state.handle.transferID)
        drainTasks.removeValue(forKey: state.handle.transferID)?.cancel()
        await downloadInternal(entry, at: state.sourcePath, mode: .resume)
    }

    /// `previousID`: the dropped transfer this one continues.
    func downloadInternal(
        _ entry: RemoteFile,
        at path: RemotePath,
        mode: DownloadMode,
        retrying previousID: UInt32? = nil
    ) async {
        let folder = downloadFolderURL()
        let started = folder.startAccessingSecurityScopedResource()
        defer { if started { folder.stopAccessingSecurityScopedResource() } }

        let urls = PartialDownloadURL(finalDestination: folder.appendingPathComponent(entry.name))
        let onDiskSize = Self.partialSize(at: urls.partial)

        let existingSize: UInt64
        switch mode {
        case .fresh:
            existingSize = 0
            // Drop any previous-run partial so fresh bytes don't append
            // onto stale ones.
            try? FileManager.default.removeItem(at: urls.partial)
        case .resume:
            // Only a partial is resumed. A shorter finished file may be
            // another version, so it's downloaded afresh.
            existingSize = onDiskSize
            let hasPartial = FileManager.default.fileExists(atPath: urls.partial.path)
            let localSize = hasPartial ? onDiskSize : Self.partialSize(at: urls.final)
            if previousID == nil, localSize > 0, localSize >= UInt64(entry.size) {
                return
            }
        }

        let handle: TransferHandle
        do {
            handle = try await beginDownload(path, entry.name, existingSize)
        } catch {
            if let previousID {
                await retryOrFail(error, transferID: previousID, urls: urls)
            } else {
                present(error)
            }
            return
        }
        if previousID != nil, Task.isCancelled {
            try? await cancelTransferAt(handle)
            return
        }

        var state = TransferState(
            handle: handle,
            displayName: entry.name,
            destination: urls.final,
            direction: .download,
            sourcePath: path,
            sourceFile: entry,
            bytesWritten: existingSize,
            status: .running
        )
        if let previousID {
            state.retryAttempt = transfers.removeValue(forKey: previousID)?.retryAttempt ?? 0
            drainTasks.removeValue(forKey: previousID)
        }
        transfers[handle.transferID] = state

        // Attach the resume xattr BEFORE the first byte hits disk.
        if let seed = metadataSeed() {
            let metadata = PartialDownloadMetadata(
                seed: seed,
                remotePath: path.components,
                remoteFileName: entry.name,
                totalSize: UInt64(entry.size)
            )
            try? FileManager.default.createDirectory(
                at: urls.partial.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if !FileManager.default.fileExists(atPath: urls.partial.path) {
                try? Data().write(to: urls.partial)
            }
            try? PartialDownloadXattr.write(metadata, to: urls.partial)
        }

        drainTasks[handle.transferID] = Task { [weak self, folder, urls] in
            await self?.drainDownload(
                handle: handle,
                folder: folder,
                urls: urls,
                resumeOffset: existingSize,
                expectedTotalBytes: UInt64(entry.size)
            )
        }
    }

    static func partialSize(at url: URL) -> UInt64 {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else { return 0 }
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path),
              let sizeNumber = attrs[.size] as? NSNumber else { return 0 }
        return sizeNumber.uint64Value
    }

    private func drainDownload(
        handle: TransferHandle,
        folder: URL,
        urls: PartialDownloadURL,
        resumeOffset: UInt64,
        expectedTotalBytes: UInt64
    ) async {
        let started = folder.startAccessingSecurityScopedResource()
        defer { if started { folder.stopAccessingSecurityScopedResource() } }

        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(
                at: urls.partial.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
        } catch {
            updateTransfer(id: handle.transferID) { state in
                state.status = .failed(
                    "couldn't create download folder: \(error.localizedDescription)"
                )
            }
            return
        }

        if resumeOffset == 0 || !fileManager.fileExists(atPath: urls.partial.path) {
            do {
                try Data().write(to: urls.partial, options: [])
            } catch {
                updateTransfer(id: handle.transferID) { state in
                    state.status = .failed(
                        "couldn't create \(urls.partial.lastPathComponent): \(error.localizedDescription)"
                    )
                }
                return
            }
        }
        guard let writer = try? FileHandle(forWritingTo: urls.partial) else {
            updateTransfer(id: handle.transferID) { state in
                state.status = .failed("couldn't open \(urls.partial.lastPathComponent) for writing")
            }
            return
        }
        defer { try? writer.close() }

        if resumeOffset > 0 {
            _ = try? writer.seekToEnd()
        }

        do {
            for try await chunk in downloadBytes(handle) {
                if Task.isCancelled { return }
                do { try writer.write(contentsOf: chunk) } catch { throw LocalFileError(underlying: error) }
                updateTransfer(id: handle.transferID) { state in
                    state.bytesWritten &+= UInt64(chunk.count)
                    state.recordSample(bytes: state.bytesWritten)
                }
            }
            // A cancelled stream just ends; don't report it as finished.
            guard !Task.isCancelled else { return }
            try? writer.close()
            do {
                try Self.completePartialDownload(urls: urls, expectedTotalBytes: expectedTotalBytes)
            } catch {
                throw LocalFileError(underlying: error)
            }
            // Write the buffered rsrc to the renamed final file's named
            // fork. Empty rsrc / non-framed sessions are a no-op.
            let resourceFork = await consumeResourceFork(handle.transferID)
            if !resourceFork.isEmpty {
                let rsrcURL = urls.final.appendingPathComponent("..namedfork/rsrc")
                try? resourceFork.write(to: rsrcURL)
            }
            updateTransfer(id: handle.transferID) { state in
                state.status = .completed
            }
            if let finalState = transfers[handle.transferID] {
                onTransferFinished?(finalState)
            }
        } catch {
            try? writer.close()
            await retryOrFail(error, transferID: handle.transferID, urls: urls)
        }
    }

    /// Strip the resume xattr and rename `.heidrunpart` → `<final>`. If
    /// the bytes-on-disk count is short, leave the partial so a resume
    /// can pick it up.
    private static func completePartialDownload(
        urls: PartialDownloadURL,
        expectedTotalBytes: UInt64
    ) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: urls.partial.path) else { return }
        let attrs = try fileManager.attributesOfItem(atPath: urls.partial.path)
        let actualSize = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        guard expectedTotalBytes == 0 || actualSize >= expectedTotalBytes else {
            return
        }
        try PartialDownloadXattr.remove(from: urls.partial)
        if fileManager.fileExists(atPath: urls.final.path) {
            try fileManager.removeItem(at: urls.final)
        }
        try fileManager.moveItem(at: urls.partial, to: urls.final)
    }

    /// Stream `entry` into `destination` for the row file-promise's
    /// `writePromiseTo`. AppKit calls it AFTER the drop, so streaming on
    /// the main actor can't deadlock Finder. Surfaces a TransferState
    /// like a regular download and rethrows on failure.
    public func downloadFile(_ entry: RemoteFile, at path: RemotePath, to destination: URL) async throws {
        let handle = try await beginDownload(path, entry.name, 0)
        transfers[handle.transferID] = TransferState(
            handle: handle,
            displayName: entry.name,
            destination: destination,
            direction: .download,
            sourcePath: path,
            sourceFile: entry,
            bytesWritten: 0,
            status: .running
        )
        do {
            let fileManager = FileManager.default
            if !fileManager.fileExists(atPath: destination.path) {
                fileManager.createFile(atPath: destination.path, contents: nil)
            }
            let writer = try FileHandle(forWritingTo: destination)
            defer { try? writer.close() }
            for try await chunk in downloadBytes(handle) {
                try writer.write(contentsOf: chunk)
                updateTransfer(id: handle.transferID) { state in
                    state.bytesWritten &+= UInt64(chunk.count)
                    state.recordSample(bytes: state.bytesWritten)
                }
            }
            try? writer.close()
            // Carry the rsrc fork to the destination's named fork.
            let resourceFork = await consumeResourceFork(handle.transferID)
            if !resourceFork.isEmpty {
                let rsrcURL = destination.appendingPathComponent("..namedfork/rsrc")
                try? resourceFork.write(to: rsrcURL)
            }
            updateTransfer(id: handle.transferID) { $0.status = .completed }
            if let final = transfers[handle.transferID] { onTransferFinished?(final) }
        } catch {
            updateTransfer(id: handle.transferID) { $0.status = .failed(String(describing: error)) }
            throw error
        }
    }

    /// True when a folder with `entry.name` already exists in the download
    /// folder — drives the Replace / Merge / Cancel prompt.
    public func localFolderExists(for entry: RemoteFile) -> Bool {
        let folder = downloadFolderURL()
        let started = folder.startAccessingSecurityScopedResource()
        defer { if started { folder.stopAccessingSecurityScopedResource() } }
        let destination = folder.appendingPathComponent(entry.name, isDirectory: true)
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: destination.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    /// Recursively download a folder `entry`, recreating the server's
    /// subtree under the download folder. Drives the legacy folder-
    /// download framing (TX 210) over the side channel. `.merge` (default)
    /// keeps existing files and resumes partials; `.replace` deletes the
    /// existing local folder first. Defaults to `currentPath`; the
    /// TaskManager Resume button hands an explicit `at:`.
    public func downloadFolder(
        _ entry: RemoteFile,
        at explicitPath: RemotePath? = nil,
        mode: FolderDownloadMode = .merge
    ) async {
        let folderName = entry.name
        guard !folderName.isEmpty else { return }

        let sourcePath = explicitPath ?? currentPath
        let downloadRoot = downloadFolderURL()
        let destinationRoot = downloadRoot.appendingPathComponent(folderName, isDirectory: true)

        let handle: TransferHandle
        do {
            handle = try await beginFolderDownload(sourcePath, folderName)
        } catch {
            present(error)
            return
        }

        transfers[handle.transferID] = TransferState(
            handle: handle,
            displayName: folderName + "/",
            destination: destinationRoot,
            direction: .download,
            sourcePath: sourcePath,
            // `sourceFile: nil` on purpose: TransferState.totalSize uses a
            // download's sourceFile.size, but a folder's size is 0 (it
            // carries itemCount, not bytes) — that zeroes the progress
            // bar. The handle's totalSize (the server's framed folder
            // total) is the right denominator. nil also keeps the
            // single-file TaskManager Resume button from mis-firing on a
            // folder.
            sourceFile: nil,
            bytesWritten: 0,
            status: .running
        )
        drainTasks[handle.transferID] = Task { [weak self, downloadRoot, destinationRoot] in
            await self?.drainFolderDownload(
                handle: handle,
                downloadRoot: downloadRoot,
                destinationRoot: destinationRoot,
                mode: mode
            )
        }
    }

    private func drainFolderDownload(
        handle: TransferHandle,
        downloadRoot: URL,
        destinationRoot: URL,
        mode: FolderDownloadMode
    ) async {
        let started = downloadRoot.startAccessingSecurityScopedResource()
        defer { if started { downloadRoot.stopAccessingSecurityScopedResource() } }

        let fileManager = FileManager.default

        // Replace: wipe the existing local folder so stale files that are
        // no longer on the server don't linger. Merge leaves it in place
        // and the resume provider keeps/extends existing files.
        if mode == .replace {
            try? fileManager.removeItem(at: destinationRoot)
        }

        // No per-file resume: heidrun-server ignores the folder resume
        // offset and re-sends the whole file (ServerFolderDownload "resume
        // offset is ignored"). Requesting resume therefore wrote the full
        // payload at the existing file's end — doubling/corrupting it. So
        // always download fresh; `writeFolderItem` overwrites at offset 0.
        // Stale files not on the server are still kept (merge) unless the
        // user chose Replace, which wiped the folder above.
        let resumeProvider: FolderDownloadResumeProvider = { _ in nil }

        do {
            try fileManager.createDirectory(at: destinationRoot, withIntermediateDirectories: true)
        } catch {
            updateTransfer(id: handle.transferID) { state in
                state.status = .failed(
                    "couldn't create \(destinationRoot.lastPathComponent): \(error.localizedDescription)"
                )
            }
            return
        }

        // Live progress: the decoder reports each data-fork window's byte
        // delta as it arrives, so the bar moves during a file instead of
        // jumping when the whole file lands.
        let onProgress: @Sendable (Int) async -> Void = { [weak self] delta in
            await self?.addFolderDownloadProgress(id: handle.transferID, delta: delta)
        }

        do {
            for try await item in folderDownloadItems(handle, resumeProvider, onProgress) {
                if Task.isCancelled { return }
                let itemURL = item.relativePath.reduce(destinationRoot) { partial, component in
                    partial.appendingPathComponent(component)
                }
                if item.isDirectory {
                    try fileManager.createDirectory(at: itemURL, withIntermediateDirectories: true)
                    continue
                }
                try fileManager.createDirectory(
                    at: itemURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try Self.writeFolderItem(item, to: itemURL)
            }
            // Snap to 100%: we tally data-fork bytes, but the server's
            // total is the framed envelope size (headers + forks), so
            // force the bar full on success — same as drainUpload.
            updateTransfer(id: handle.transferID) { state in
                state.bytesWritten = state.totalSize
                state.status = .completed
            }
            if let final = transfers[handle.transferID] {
                onTransferFinished?(final)
            }
        } catch {
            if Task.isCancelled { return }
            updateTransfer(id: handle.transferID) { state in
                state.status = .failed(String(describing: error))
            }
        }
    }

    /// Write one folder-download file item to disk. Folder downloads don't
    /// resume — each file arrives whole — so always overwrite; never seek
    /// and append (that doubled files when the server re-sent a complete
    /// one). Resource forks go to the destination's named fork.
    private static func writeFolderItem(_ item: FolderDownloadItem, to url: URL) throws {
        try item.data.write(to: url)
        if !item.resourceFork.isEmpty {
            let rsrcURL = url.appendingPathComponent("..namedfork/rsrc")
            try? item.resourceFork.write(to: rsrcURL)
        }
    }

    // MARK: - Uploads

    /// Push a local file. Defaults to `currentPath`; Replace / Resume
    /// hand an explicit `at:` so a re-issued upload survives the user
    /// navigating away while the conflict alert was up.
    public func upload(fileURL: URL, at explicitPath: RemotePath? = nil, resume: Bool = false) async {
        let fileManager = FileManager.default
        let name = fileURL.lastPathComponent
        guard !name.isEmpty else { return }

        let attrs: [FileAttributeKey: Any]
        do {
            attrs = try fileManager.attributesOfItem(atPath: fileURL.path)
        } catch {
            present(error)
            return
        }
        guard let sizeNumber = attrs[.size] as? NSNumber else {
            present(PresentableError("could not read size of \(name)"))
            return
        }
        let size = sizeNumber.uint64Value
        // Files over 4 GiB need the negotiated large-file capability; the
        // legacy 32-bit size fields can't represent them. Allow them only
        // when the server advertised support.
        if size > UInt64(UInt32.max), !(await largeFilesSupported()) {
            present(PresentableError("\(name) is larger than 4 GB and this server doesn't support large-file transfers"))
            return
        }

        let content: Data
        do {
            // `.mappedIfSafe` avoids pulling huge files into RAM at once;
            // the chunked sender slices into 64KB windows over the map.
            content = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
        } catch {
            present(error)
            return
        }

        let handle: TransferHandle
        let targetPath = explicitPath ?? currentPath
        do {
            handle = try await beginUpload(targetPath, name, size, resume)
        } catch let hotlineError as HotlineError {
            // Park the conflict so the view can present Replace / Resume
            // / Cancel. Snapshot `targetPath` for the same reason as
            // `replacePendingUpload` — the user can navigate away while
            // the alert is up.
            if case let .fileAlreadyExists(message) = hotlineError {
                pendingUploadConflict = PendingUploadConflict(
                    fileURL: fileURL,
                    targetPath: targetPath,
                    targetName: name,
                    serverMessage: message ?? "A file with that name already exists on the server."
                )
                return
            }
            present(hotlineError)
            return
        } catch {
            present(error)
            return
        }

        // Real HFS type/creator codes: FinderInfo xattr if present (classic
        // Mac files), else the extension table. Without this Get Info
        // shows `????` / `....` on the server.
        let codes = HFSCodes.resolve(fileURL: fileURL)
        let createdAt = (attrs[.creationDate] as? Date) ?? Date()
        let modifiedAt = (attrs[.modificationDate] as? Date) ?? createdAt
        // Resource fork bytes from the file's macOS named fork. Empty
        // `Data()` for the 99% of files that have no rsrc.
        let resourceForkURL = fileURL.appendingPathComponent("..namedfork/rsrc")
        let resourceFork = (try? Data(contentsOf: resourceForkURL)) ?? Data()

        transfers[handle.transferID] = TransferState(
            handle: handle,
            displayName: name,
            destination: nil,
            direction: .upload,
            sourcePath: targetPath,
            sourceFile: nil,
            bytesWritten: 0,
            status: .running
        )
        drainTasks[handle.transferID] = Task { [weak self] in
            await self?.drainUpload(
                content: content,
                handle: handle,
                fileName: name,
                type: codes.type,
                creator: codes.creator,
                creationDate: createdAt,
                modificationDate: modifiedAt,
                resourceFork: resourceFork
            )
        }
    }

    /// Recursively upload `folderURL`. Walks the local tree once to build
    /// the per-item list + total size, then drives the legacy folder-
    /// upload framing (TX 213) over the side channel. Defaults to
    /// `currentPath`; a Finder drop onto a folder row hands an explicit `at:`.
    public func uploadFolder(folderURL: URL, at explicitPath: RemotePath? = nil) async {
        let folderName = folderURL.lastPathComponent
        guard !folderName.isEmpty else { return }
        let targetPath = explicitPath ?? currentPath

        let items: [FolderUploadItem]
        let totalSize: UInt64
        do {
            (items, totalSize) = try Self.collectFolderItems(at: folderURL)
        } catch {
            present(error)
            return
        }
        guard !items.isEmpty else {
            present(PresentableError("\(folderName) is empty — nothing to upload"))
            return
        }
        if totalSize > UInt64(UInt32.max), !(await largeFilesSupported()) {
            present(PresentableError("\(folderName) is larger than 4 GB and this server doesn't support large-file transfers"))
            return
        }
        let itemCount = UInt16(clamping: items.count)

        let handle: TransferHandle
        do {
            handle = try await beginFolderUpload(targetPath, folderName, totalSize, itemCount, false)
        } catch {
            present(error)
            return
        }

        transfers[handle.transferID] = TransferState(
            handle: handle,
            displayName: folderName + "/",
            destination: nil,
            direction: .upload,
            sourcePath: targetPath,
            sourceFile: nil,
            bytesWritten: 0,
            status: .running
        )
        drainTasks[handle.transferID] = Task { [weak self] in
            await self?.drainFolderUpload(items: items, handle: handle)
        }
    }

    private func drainUpload(
        content: Data,
        handle: TransferHandle,
        fileName: String,
        type: HeidrunCore.FourCharCode,
        creator: HeidrunCore.FourCharCode,
        creationDate: Date,
        modificationDate: Date,
        resourceFork: Data
    ) async {
        let id = handle.transferID
        let totalSize = handle.totalSize
        let progress: @Sendable (UInt64) async -> Void = { [weak self] sent in
            await self?.applyUploadProgress(id: id, sent: sent, totalSize: totalSize)
        }
        do {
            try await sendUploadBytes(content, handle, fileName, type, creator, creationDate, modificationDate, resourceFork, progress)
            if Task.isCancelled { return }
            updateTransfer(id: id) { state in
                state.bytesWritten = totalSize
                state.status = .completed
            }
            if let final = transfers[id] {
                onTransferFinished?(final)
            }
        } catch {
            if Task.isCancelled { return }
            updateTransfer(id: id) { state in
                state.status = .failed(String(describing: error))
            }
        }
    }

    private func drainFolderUpload(items: [FolderUploadItem], handle: TransferHandle) async {
        let id = handle.transferID
        let totalSize = handle.totalSize
        let progress: @Sendable (UInt64) async -> Void = { [weak self] sent in
            await self?.applyUploadProgress(id: id, sent: sent, totalSize: totalSize)
        }
        do {
            try await sendFolderUploadBytes(items, handle, progress)
            if Task.isCancelled { return }
            updateTransfer(id: id) { state in
                state.bytesWritten = totalSize
                state.status = .completed
            }
            if let final = transfers[id] {
                onTransferFinished?(final)
            }
        } catch {
            if Task.isCancelled { return }
            updateTransfer(id: id) { state in
                state.status = .failed(String(describing: error))
            }
        }
    }

    /// Walk `folderURL` depth-first. Directories appear before their
    /// children — the legacy server needs parents on disk before files.
    private static func collectFolderItems(at folderURL: URL) throws -> ([FolderUploadItem], UInt64) {
        let fileManager = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey]
        guard let enumerator = fileManager.enumerator(
            at: folderURL,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else {
            throw CocoaError(.fileReadUnknown)
        }
        let rootComponents = folderURL.standardizedFileURL.pathComponents
        var items: [FolderUploadItem] = []
        var totalSize: UInt64 = 0
        for case let url as URL in enumerator {
            let standardized = url.standardizedFileURL
            let values = try standardized.resourceValues(forKeys: keys)
            let isDirectory = values.isDirectory ?? false
            let pathComponents = standardized.pathComponents
            guard pathComponents.count > rootComponents.count else { continue }
            let relativePath = Array(pathComponents[rootComponents.count...])
            guard !relativePath.isEmpty else { continue }
            if isDirectory {
                items.append(FolderUploadItem(relativePath: relativePath, isDirectory: true))
            } else {
                let data = try Data(contentsOf: standardized, options: [.mappedIfSafe])
                items.append(FolderUploadItem(
                    relativePath: relativePath,
                    isDirectory: false,
                    data: data
                ))
                totalSize &+= UInt64(data.count)
            }
        }
        return (items, totalSize)
    }

    /// Accumulate a folder-download data-fork delta into the transfer.
    func addFolderDownloadProgress(id: UInt32, delta: Int) {
        updateTransfer(id: id) { state in
            state.bytesWritten &+= UInt64(delta)
            state.recordSample(bytes: state.bytesWritten)
        }
    }

    private func applyUploadProgress(id: UInt32, sent: UInt64, totalSize: UInt64) {
        updateTransfer(id: id) { state in
            state.bytesWritten = min(sent, totalSize)
            state.recordSample(bytes: state.bytesWritten)
        }
    }

    // MARK: - Upload-conflict resolution

    /// Replace the existing server file: delete then re-upload.
    ///
    /// **Takes `pending` as a parameter (not via `self.pendingUploadConflict`).**
    /// SwiftUI clears the alert's isPresented binding synchronously on
    /// the button tap, and our binding-set wires that to
    /// `cancelPendingUpload()` which nils the VM field BEFORE the
    /// dispatched Task runs — so a `guard let pending = pendingUploadConflict`
    /// would always fail and the delete would never reach the wire.
    ///
    /// Hotline TX 204 is fire-and-forget. To confirm the delete
    /// committed, follow up with `listFiles`; if the file is still
    /// present the delete was silently refused and we re-park the
    /// conflict with `replaceAttemptFailed`.
    public func replacePendingUpload(_ pending: PendingUploadConflict) async {
        pendingUploadConflict = nil
        do {
            try await deleteEntryAt(pending.targetPath, pending.targetName)
            let listing = try await listFiles(pending.targetPath)
            if listing.contains(where: { $0.name == pending.targetName }) {
                pendingUploadConflict = PendingUploadConflict(
                    fileURL: pending.fileURL,
                    targetPath: pending.targetPath,
                    targetName: pending.targetName,
                    serverMessage: pending.serverMessage,
                    replaceAttemptFailed: true
                )
                return
            }
        } catch {
            present(error)
            return
        }
        await upload(fileURL: pending.fileURL, at: pending.targetPath, resume: false)
    }

    /// Re-issue with `resume=true`. Takes the conflict as a parameter
    /// for the same SwiftUI alert-binding-race reason as `replacePendingUpload`.
    public func resumePendingUpload(_ pending: PendingUploadConflict) async {
        pendingUploadConflict = nil
        await upload(fileURL: pending.fileURL, at: pending.targetPath, resume: true)
    }

    public func cancelPendingUpload() {
        pendingUploadConflict = nil
    }

    // MARK: - Cancel / cleanup

    public func cancel(_ handle: TransferHandle) async {
        drainTasks.removeValue(forKey: handle.transferID)?.cancel()
        do {
            try await cancelTransferAt(handle)
            transfers.removeValue(forKey: handle.transferID)
        } catch { present(error) }
    }

    public func clearFinishedTransfers() {
        transfers = transfers.filter { _, state in
            state.status == .running
        }
    }

    func updateTransfer(id: UInt32, mutate: (inout TransferState) -> Void) {
        guard var state = transfers[id] else { return }
        mutate(&state)
        transfers[id] = state
    }
}

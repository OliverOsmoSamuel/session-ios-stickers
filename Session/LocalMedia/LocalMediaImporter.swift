// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import Foundation
import ZIPFoundation

struct LocalMediaBatch: Sendable {
    var candidates: [LocalMediaCandidate]
    var skipped: [String: Int]
}

struct LocalMediaCandidate: Sendable {
    let data: Data
    let kind: LocalMediaKind
    let isClip: Bool
}

/// Reads selected files without retaining names, transcripts, archives or extraction directories.
enum LocalMediaImporter {
    private static let maximumArchiveBytes: Int = 250 * 1_024 * 1_024
    private static let maximumEntries: Int = 2_000
    private static let maximumCandidates: Int = 100
    private static let maximumOutputBytes: Int = 100 * 1_024 * 1_024
    private static let maximumCandidateBytes: Int = 10_000_000
    private static let chunkSize: Int = 64 * 1_024

    enum ImportError: Error, LocalizedError {
        case invalidArchive
        case encryptedArchive
        case archiveLimit
        case entryLimit
        case outputLimit
        case candidateLimit
        case mediaLimit

        var errorDescription: String? {
            switch self {
                case .invalidArchive: return "This ZIP is malformed or uses an unsupported archive structure."
                case .encryptedArchive: return "Encrypted ZIP entries are not supported."
                case .archiveLimit: return "The ZIP exceeds the 250 MiB limit."
                case .entryLimit: return "The import exceeds the 2,000 entry limit. Choose a smaller export."
                case .outputLimit: return "The import reached its 100 MiB read limit."
                case .candidateLimit: return "The import reached its 100 candidate limit."
                case .mediaLimit: return "This image or clip exceeds the 10 MB limit."
            }
        }
    }

    static func load(_ urls: [URL], whatsApp: Bool = false) async throws -> LocalMediaBatch {
        let task = Task.detached(priority: .userInitiated) { () throws -> LocalMediaBatch in
            var state: State = State()
            for (index, url) in urls.enumerated() {
                try Task.checkCancellation()
                guard index < maximumEntries else { throw ImportError.entryLimit }
                guard state.batch.candidates.count < maximumCandidates else {
                    state.skip("Candidate limit")
                    continue
                }
                guard state.outputBytes < state.byteLimit else {
                    state.skip("Read limit")
                    continue
                }
                guard url.isFileURL else {
                    state.skip("Unsupported file")
                    continue
                }
                let scoped: Bool = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let coordinator: NSFileCoordinator = NSFileCoordinator()
                var coordinationError: NSError?
                var readError: Error?
                coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { coordinatedURL in
                    do {
                        if whatsApp {
                            try readExport(coordinatedURL, state: &state)
                        } else {
                            try read(coordinatedURL, state: &state)
                        }
                    }
                    catch { readError = error }
                }
                if let error = readError {
                    if error is CancellationError { throw error }
                    if let error = error as? ImportError { throw error }
                    state.skip("Unreadable file")
                }
                else if coordinationError != nil { state.skip("Unreadable file") }
            }
            return state.batch
        }
        return try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
    }

    // NSItemProvider owns the temporary file only until its callback returns.
    // Inspect it synchronously and keep only bounded, validated media in memory.
    static func readSharedArchive(_ url: URL) throws -> LocalMediaBatch {
        var state = State()
        state.byteLimit = 20 * 1_024 * 1_024
        guard url.isFileURL else { throw ImportError.invalidArchive }
        try read(url, requireArchive: true, state: &state)
        return state.batch
    }

    private struct State {
        var byteLimit = maximumOutputBytes
        var batch: LocalMediaBatch = LocalMediaBatch(candidates: [], skipped: [:])
        var outputBytes: Int = 0
        var archiveBytes: Int = 0
        var archiveEntries: Int = 0
        var folderEntries: Int = 0
        mutating func skip(_ reason: String) { batch.skipped[reason, default: 0] += 1 }
    }

    /// Use the same eligibility rules for zipped and expanded WhatsApp exports.
    private struct ExportName {
        let ext: String
        let sticker: Bool
        let clip: Bool
        var eligible: Bool { ext == "webp" || ext == "gif" || (ext == "png" && sticker) || clip }

        init(_ component: String) {
            let name = component.lowercased()
            ext = (name as NSString).pathExtension
            sticker = name.contains("sticker") || name.hasPrefix("stk-") || name.contains("-stk-")
            clip = ext == "mp4" && name.contains("-gif-")
        }
    }

    /// Scope and file coordination are held by the caller for this selection only.
    private static func readExport(_ url: URL, state: inout State) throws {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isAliasFileKey, .isPackageKey]
        let root = try url.resourceValues(forKeys: keys)
        guard root.isSymbolicLink != true, root.isAliasFile != true, root.isPackage != true else {
            state.skip("Unsupported selection")
            return
        }
        if root.isDirectory != true {
            guard url.pathExtension.lowercased() == "zip" else { state.skip("Expected a WhatsApp ZIP or folder"); return }
            try read(url, state: &state)
            return
        }
        var incomplete = false
        guard let entries = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in incomplete = true; return false }
        ) else { state.skip("Unreadable folder"); return }
        for case let child as URL in entries {
            try Task.checkCancellation()
            state.folderEntries += 1
            guard state.folderEntries <= maximumEntries else { throw ImportError.entryLimit }
            guard let values = try? child.resourceValues(forKeys: keys),
                  values.isSymbolicLink != true, values.isAliasFile != true, values.isPackage != true else {
                entries.skipDescendants()
                state.skip("Unsupported folder entry")
                continue
            }
            if values.isDirectory == true { continue }
            let name = ExportName(child.lastPathComponent)
            guard name.eligible || name.ext == "zip" else { state.skip("Unrelated file"); continue }
            guard state.batch.candidates.count < maximumCandidates else { state.skip("Candidate limit"); continue }
            guard state.outputBytes < state.byteLimit else { state.skip("Read limit"); continue }
            do { try read(child, exportName: name, state: &state) }
            catch is CancellationError { throw CancellationError() }
            catch let limit as ImportError { throw limit }
            catch { state.skip("Unreadable file") }
        }
        if incomplete { state.skip("Unreadable folder") }
    }

    private static func read(_ url: URL, exportName: ExportName? = nil, requireArchive: Bool = false, state: inout State) throws {
        let values: URLResourceValues = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize else {
            state.skip("Unsupported file")
            return
        }
        let handle: FileHandle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let prefix: Data = try handle.read(upToCount: 4) ?? Data()
        try handle.seek(toOffset: 0)
        if requireArchive || url.pathExtension.lowercased() == "zip" || (exportName == nil && prefix.starts(with: [0x50, 0x4b])) {
            guard size <= maximumArchiveBytes - state.archiveBytes else { throw ImportError.archiveLimit }
            state.archiveBytes += size
            let count: Int = try preflight(handle, size: size)
            guard count <= maximumEntries - state.archiveEntries else { throw ImportError.entryLimit }
            state.archiveEntries += count
            let archive: Archive = try Archive(url: url, accessMode: .read)
            var visited: Int = 0
            for entry in archive {
                try Task.checkCancellation()
                visited += 1
                guard visited <= maximumEntries else { throw ImportError.entryLimit }
                guard safePath(entry.path), entry.type != .symlink else {
                    state.skip("Unsafe archive entry")
                    continue
                }
                guard entry.type == .file else { continue }
                let name = ExportName((entry.path as NSString).lastPathComponent)
                if ["zip", "rar", "7z", "tar", "gz"].contains(name.ext) {
                    state.skip("Nested archive")
                    continue
                }
                guard name.eligible else {
                    state.skip("Unrelated file")
                    continue
                }
                guard state.batch.candidates.count < maximumCandidates else {
                    state.skip("Candidate limit")
                    continue
                }
                guard entry.uncompressedSize <= maximumCandidateBytes else {
                    state.skip("Media size limit")
                    continue
                }
                guard entry.uncompressedSize <= state.byteLimit - state.outputBytes else {
                    state.skip("Read limit")
                    continue
                }
                var data: Data = Data()
                do {
                    let checksum = try archive.extract(entry, bufferSize: chunkSize, skipCRC32: false) { chunk in
                        try Task.checkCancellation()
                        guard chunk.count <= state.byteLimit - state.outputBytes else { throw ImportError.outputLimit }
                        state.outputBytes += chunk.count
                        guard chunk.count <= maximumCandidateBytes - data.count else { throw ImportError.mediaLimit }
                        data.append(chunk)
                    }
                    guard checksum == entry.checksum, data.count == entry.uncompressedSize else {
                        state.skip("Invalid archive entry")
                        continue
                    }
                    if data.starts(with: [0x50, 0x4b]) {
                        state.skip("Nested archive")
                        continue
                    }
                    if data.starts(with: [0x89, 0x50, 0x4e, 0x47]), !name.sticker {
                        state.skip("Unrelated file")
                        continue
                    }
                    append(data, allowClip: name.clip, state: &state)
                }
                catch {
                    if error is CancellationError { throw error }
                    if let limit = error as? ImportError {
                        switch limit {
                            case .outputLimit: state.skip("Read limit")
                            case .mediaLimit: state.skip("Media size limit")
                            default: state.skip("Invalid archive entry")
                        }
                    }
                    else { state.skip("Invalid archive entry") }
                }
            }
            guard visited == count else { throw ImportError.invalidArchive }
        }
        else {
            guard size <= maximumCandidateBytes else { state.skip("Media size limit"); return }
            guard size <= state.byteLimit - state.outputBytes else { state.skip("Read limit"); return }
            var data: Data = Data()
            while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
                try Task.checkCancellation()
                guard chunk.count <= state.byteLimit - state.outputBytes else { state.skip("Read limit"); return }
                state.outputBytes += chunk.count
                guard chunk.count <= maximumCandidateBytes - data.count else { state.skip("Media size limit"); return }
                data.append(chunk)
            }
            if let exportName, !exportName.sticker, data.starts(with: [0x89, 0x50, 0x4e, 0x47]) {
                state.skip("Unrelated file")
                return
            }
            append(data, allowClip: exportName?.clip ?? true, state: &state)
        }
    }

    private static func append(_ data: Data, allowClip: Bool, state: inout State) {
        if allowClip && isMP4(data) {
            state.batch.candidates.append(LocalMediaCandidate(data: data, kind: .gif, isClip: true))
            return
        }
        do {
            let kind: LocalMediaKind = try LocalMediaLibrary.validate(data)
            state.batch.candidates.append(LocalMediaCandidate(data: data, kind: kind, isClip: false))
        }
        catch LocalMediaLibrary.ValidationError.dimensionLimit { state.skip("Image dimension limit") }
        catch LocalMediaLibrary.ValidationError.frameLimit { state.skip("Animation frame or pixel limit") }
        catch { state.skip("Invalid or unsupported media") }
    }

    private static func safePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"), !path.contains(":"),
              !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return false }
        let components: [String] = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        return components.enumerated().allSatisfy { index, value in
            value != "." && value != ".." && (!value.isEmpty || index == components.count - 1)
        }
    }

    /// This is only an ISO BMFF signature check. Conversion must validate video, silence and duration.
    private static func isMP4(_ data: Data) -> Bool {
        guard data.count >= 16, String(data: data[4..<8], encoding: .ascii) == "ftyp" else { return false }
        let boxSize: Int = data.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        guard boxSize >= 16, boxSize <= data.count, boxSize <= 4_096, boxSize % 4 == 0 else { return false }
        let brands: Set<String> = ["isom", "iso2", "iso3", "iso4", "iso5", "iso6", "mp41", "mp42", "avc1", "M4V ", "MSNV"]
        return stride(from: 8, to: boxSize, by: 4).contains { offset in
            offset != 12 && String(data: data[offset..<(offset + 4)], encoding: .ascii).map(brands.contains) == true
        }
    }

    /// ZIPFoundation's iterator ends silently for encrypted or malformed records. Inspect its bounded
    /// central directory first, rejecting ZIP64/multidisk structures unnecessary within our small limits.
    private static func preflight(_ handle: FileHandle, size: Int) throws -> Int {
        guard size >= 22 else { throw ImportError.invalidArchive }
        let tailSize: Int = min(size, 65_557)
        try handle.seek(toOffset: UInt64(size - tailSize))
        let tail: Data = try exact(handle, count: tailSize)
        guard let end = stride(from: tail.count - 22, through: 0, by: -1).first(where: { index in
            u32(tail, index) == 0x06054b50 && index + 22 + Int(u16(tail, index + 20)) == tail.count
        }) else { throw ImportError.invalidArchive }
        guard u16(tail, end + 4) == 0, u16(tail, end + 6) == 0,
              u16(tail, end + 8) == u16(tail, end + 10) else { throw ImportError.invalidArchive }
        let count: Int = Int(u16(tail, end + 10))
        guard count <= maximumEntries else { throw ImportError.entryLimit }
        let directorySize: Int = Int(u32(tail, end + 12))
        let offset: Int = Int(u32(tail, end + 16))
        guard offset <= size, directorySize <= size - offset,
              offset + directorySize == size - tailSize + end else { throw ImportError.invalidArchive }
        try handle.seek(toOffset: UInt64(offset))
        var consumed: Int = 0
        for _ in 0..<count {
            try Task.checkCancellation()
            guard directorySize - consumed >= 46 else { throw ImportError.invalidArchive }
            let header: Data = try exact(handle, count: 46)
            guard u32(header, 0) == 0x02014b50 else { throw ImportError.invalidArchive }
            guard u16(header, 8) & 0x0041 == 0 else { throw ImportError.encryptedArchive }
            guard u16(header, 34) == 0, u32(header, 20) != UInt32.max,
                  u32(header, 24) != UInt32.max, u32(header, 42) != UInt32.max else { throw ImportError.invalidArchive }
            let variableSize: Int = Int(u16(header, 28)) + Int(u16(header, 30)) + Int(u16(header, 32))
            consumed += 46
            guard variableSize <= directorySize - consumed else { throw ImportError.invalidArchive }
            _ = try exact(handle, count: variableSize)
            consumed += variableSize
            let localOffset: Int = Int(u32(header, 42))
            guard localOffset <= offset, offset - localOffset >= 30 else { throw ImportError.invalidArchive }
            try handle.seek(toOffset: UInt64(localOffset))
            let localHeader: Data = try exact(handle, count: 30)
            guard u32(localHeader, 0) == 0x04034b50 else { throw ImportError.invalidArchive }
            guard u16(localHeader, 6) & 0x0041 == 0 else { throw ImportError.encryptedArchive }
            try handle.seek(toOffset: UInt64(offset + consumed))
        }
        guard consumed == directorySize else { throw ImportError.invalidArchive }
        return count
    }

    private static func exact(_ handle: FileHandle, count: Int) throws -> Data {
        let data: Data = try handle.read(upToCount: count) ?? Data()
        guard data.count == count else { throw ImportError.invalidArchive }
        return data
    }

    private static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(u16(data, offset)) | (UInt32(u16(data, offset + 2)) << 16)
    }
}

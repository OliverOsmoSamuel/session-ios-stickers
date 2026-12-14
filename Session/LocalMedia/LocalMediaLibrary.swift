// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import Foundation
import ImageIO
import CryptoKit
import UniformTypeIdentifiers

enum LocalMediaKind: String, Sendable {
    case sticker
    case gif
}

struct LocalMediaItem: Identifiable, Sendable, Equatable {
    let id: String
    let kind: LocalMediaKind
    let url: URL
}

/// Stores only validated media bytes. Names and metadata from the Files provider never enter this library.
actor LocalMediaLibrary {
    // Only the share extension writes here. Existing private imports stay in Application Support.
    static var groupDirectory: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "AppGroupsId") as? String,
              !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("SharedReactions", isDirectory: true)
    }

    static let shared: LocalMediaLibrary = LocalMediaLibrary(
        root: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LocalMedia", isDirectory: true),
        sharedRoot: groupDirectory
    )

    private let root: URL
    private let sharedRoot: URL?
    private var directories: [URL] { [root, sharedRoot].compactMap { $0 } }
    private static let maximumBytes: Int = 10_000_000
    private static let maximumDimension: Int = 2_048
    private static let maximumFrames: Int = 180
    private static let maximumFramePixels: Int = 40_000_000

    enum ValidationError: Error, LocalizedError {
        case invalidMedia
        case unsupportedFormat
        case byteLimit
        case dimensionLimit
        case frameLimit
        case invalidItem

        var errorDescription: String? {
            switch self {
                case .invalidMedia: return "This file is not a complete, readable image."
                case .unsupportedFormat: return "Choose a PNG, WebP or GIF image."
                case .byteLimit: return "This image exceeds the 10 MB limit."
                case .dimensionLimit: return "This image exceeds the 2,048 pixel dimension limit."
                case .frameLimit: return "This animation exceeds the frame or decoded pixel limit."
                case .invalidItem: return "This saved item is unavailable."
            }
        }
    }

    init(root: URL, sharedRoot: URL? = nil) {
        self.sharedRoot = sharedRoot?.standardizedFileURL
        self.root = root.standardizedFileURL
    }

    func items() throws -> [LocalMediaItem] {
        var seen = Set<String>()
        return try directories.flatMap { try items(in: $0) }.filter { seen.insert($0.id).inserted }
    }

    private func items(in root: URL) throws -> [LocalMediaItem] {
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        let urls: [URL] = try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )
        return urls.compactMap { url -> LocalMediaItem? in
            let id = url.deletingPathExtension().lastPathComponent
            guard
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                values.isRegularFile == true,
                values.isSymbolicLink != true,
                let size = values.fileSize,
                size > 0, size <= Self.maximumBytes,
                id.count == 64, id.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
                ["png", "webp", "gif"].contains(url.pathExtension)
            else { return nil }
            return LocalMediaItem(id: id, kind: url.pathExtension == "gif" ? .gif : .sticker, url: url)
        }.sorted { $0.id < $1.id }
    }

    /// A duplicate returns nil and leaves the existing file intact.
    func save(_ data: Data) throws -> LocalMediaItem? {
        let info = try Self.inspect(data)
        let identifier: String = Self.identifier(data)
        let destination: URL = root.appendingPathComponent("\(identifier).\(info.fileExtension)")
        if directories.contains(where: {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent(destination.lastPathComponent).path)
        }) { return nil }
        try prepareDirectory()
        do {
            try data.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values: URLResourceValues = URLResourceValues()
            values.isExcludedFromBackup = true
            var protectedURL: URL = destination
            try protectedURL.setResourceValues(values)
            return LocalMediaItem(id: identifier, kind: info.kind, url: destination)
        }
        catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    func remove(_ item: LocalMediaItem) throws {
        guard
            item.id.count == 64,
            item.id.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
            directories.contains(item.url.deletingLastPathComponent().standardizedFileURL),
            item.url.deletingPathExtension().lastPathComponent == item.id,
            ["png", "webp", "gif"].contains(item.url.pathExtension)
        else { throw ValidationError.invalidItem }
        // A reaction may have been imported independently through both entry points.
        for directory in directories {
            let target = directory.appendingPathComponent(item.url.lastPathComponent)
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
        }
    }

    func reset() throws {
        for directory in directories where FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    nonisolated static func validate(_ data: Data) throws -> LocalMediaKind {
        try inspect(data).kind
    }

    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: root.path
        )
        var values: URLResourceValues = URLResourceValues()
        values.isExcludedFromBackup = true
        var directory: URL = root
        try directory.setResourceValues(values)
    }

    nonisolated static func identifier(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Bounds every frame before decoding any frame, then verifies that all frames actually decode.
    private nonisolated static func inspect(_ data: Data) throws -> (kind: LocalMediaKind, fileExtension: String) {
        guard data.count <= maximumBytes else { throw ValidationError.byteLimit }
        guard
            !data.isEmpty,
            let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
            CGImageSourceGetStatus(source) == .statusComplete,
            let detectedType = CGImageSourceGetType(source) as String?
        else { throw ValidationError.invalidMedia }
        let info: (kind: LocalMediaKind, fileExtension: String)
        switch detectedType {
            case UTType.png.identifier: info = (.sticker, "png")
            case UTType.webP.identifier: info = (.sticker, "webp")
            case UTType.gif.identifier: info = (.gif, "gif")
            default: throw ValidationError.unsupportedFormat
        }
        let count: Int = CGImageSourceGetCount(source)
        // Session strips PNG metadata by re-encoding the first frame.
        guard info.fileExtension != "png" || count == 1 else { throw ValidationError.unsupportedFormat }
        guard count > 0, count <= maximumFrames else { throw ValidationError.frameLimit }
        var totalPixels: Int = 0
        for index in 0..<count {
            guard
                let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
                let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
                width > 0, height > 0
            else { throw ValidationError.invalidMedia }
            guard width <= maximumDimension, height <= maximumDimension else { throw ValidationError.dimensionLimit }
            totalPixels += width * height
            guard totalPixels <= maximumFramePixels else { throw ValidationError.frameLimit }
        }
        for index in 0..<count {
            let decoded: Bool = autoreleasepool {
                CGImageSourceCreateImageAtIndex(source, index, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) != nil
            }
            guard decoded, CGImageSourceGetStatusAtIndex(source, index) == .statusComplete else {
                throw ValidationError.invalidMedia
            }
        }
        return info
    }
}

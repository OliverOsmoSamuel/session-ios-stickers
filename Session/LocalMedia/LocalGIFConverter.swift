// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import Foundation
import UIKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Converts only a bounded, local, silent MP4. Originals are never saved by this converter.
internal enum LocalGIFConverter {
    private static let maximumBytes: Int = 10_000_000
    // A 100 ms GIF delay is representable exactly and stays below the 12 fps ceiling.
    private static let framesPerSecond: Double = 10

    enum ConversionError: LocalizedError {
        case invalidInput, unsupportedClip, tooMuchWork, outputFailed

        var errorDescription: String? {
            switch self {
                case .invalidInput: return "Choose a valid local MP4 smaller than 10 MB."
                case .unsupportedClip: return "Choose a silent MP4 no longer than 10 seconds."
                case .tooMuchWork: return "This clip exceeds the supported dimensions or conversion limits."
                case .outputFailed: return "This clip could not be converted to a GIF smaller than 10 MB."
            }
        }
    }

    static func convert(_ url: URL) async throws -> Data {
        do {
            try Task.checkCancellation()
            try validateFile(url)
            let asset: AVURLAsset = AVURLAsset(url: url, options: [
                AVURLAssetPreferPreciseDurationAndTimingKey: true,
                // Do not resolve even local external media references in a selected container.
                AVURLAssetReferenceRestrictionsKey: NSNumber(value: UInt(0xFFFF))
            ])
            let duration: CMTime = try await asset.load(.duration)
            let seconds: Double = CMTimeGetSeconds(duration)
            let tracks: [AVAssetTrack] = try await asset.load(.tracks)
            guard seconds.isFinite, seconds > 0, seconds <= 10,
                  tracks.count == 1, let track: AVAssetTrack = tracks.first,
                  track.mediaType == .video else { throw ConversionError.unsupportedClip }
            let naturalSize: CGSize = try await track.load(.naturalSize)
            let transform: CGAffineTransform = try await track.load(.preferredTransform)
            let oriented: CGRect = CGRect(origin: .zero, size: naturalSize).applying(transform)
            let width: Double = abs(Double(oriented.width))
            let height: Double = abs(Double(oriented.height))
            guard naturalSize.width.isFinite, naturalSize.height.isFinite,
                  naturalSize.width > 0, naturalSize.height > 0,
                  naturalSize.width <= 2048, naturalSize.height <= 2048,
                  width.isFinite, height.isFinite, width > 0, height > 0,
                  width <= 2048, height <= 2048 else { throw ConversionError.tooMuchWork }

            let count: Int = max(1, Int(ceil(seconds * framesPerSecond)))
            let scale: Double = min(1, 480 / max(width, height))
            let pixelsPerFrame: Double = ceil(width * scale) * ceil(height * scale)
            guard count <= 180, Double(naturalSize.width * naturalSize.height) * Double(count) <= 40_000_000,
                  pixelsPerFrame * Double(count) <= 40_000_000 else {
                throw ConversionError.tooMuchWork
            }
            let generator: AVAssetImageGenerator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 480, height: 480)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            defer { generator.cancelAllCGImageGeneration() }

            let output: NSMutableData = NSMutableData()
            guard let destination: CGImageDestination = CGImageDestinationCreateWithData(
                output, UTType.gif.identifier as CFString, count, nil
            ) else { throw ConversionError.outputFailed }
            CGImageDestinationSetProperties(destination, [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
            ] as CFDictionary)
            let frameProperties: CFDictionary = [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / framesPerSecond]
            ] as CFDictionary
            var decodedPixels: Int = 0
            for index in 0..<count {
                try Task.checkCancellation()
                try autoreleasepool {
                    let time: CMTime = CMTime(seconds: Double(index) / framesPerSecond, preferredTimescale: 600)
                    let image: CGImage = try generator.copyCGImage(at: time, actualTime: nil)
                    decodedPixels += image.width * image.height
                    guard image.width <= 480, image.height <= 480,
                          decodedPixels <= 40_000_000 else { throw ConversionError.tooMuchWork }
                    CGImageDestinationAddImage(destination, image, frameProperties)
                }
                guard output.length <= maximumBytes else { throw ConversionError.outputFailed }
            }
            guard CGImageDestinationFinalize(destination), output.length > 0,
                  output.length <= maximumBytes else { throw ConversionError.outputFailed }
            try Task.checkCancellation()
            return output as Data
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ConversionError {
            throw error
        } catch {
            // AVFoundation and filesystem errors can include private source URLs.
            throw ConversionError.outputFailed
        }
    }

    private static func validateFile(_ url: URL) throws {
        guard url.isFileURL else { throw ConversionError.invalidInput }
        let values: URLResourceValues = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size: Int = values.fileSize, size > 0, size <= maximumBytes else {
            throw ConversionError.invalidInput
        }
        let handle: FileHandle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let bytes: [UInt8] = Array(try handle.read(upToCount: 4096) ?? Data())
        guard bytes.count >= 16 else { throw ConversionError.invalidInput }
        let boxSize: Int = bytes[0..<4].reduce(0) { ($0 << 8) | Int($1) }
        guard boxSize >= 16, boxSize <= bytes.count, boxSize.isMultiple(of: 4),
              String(bytes: bytes[4..<8], encoding: .ascii) == "ftyp" else {
            throw ConversionError.invalidInput
        }
        let accepted: Set<String> = ["isom", "iso2", "iso3", "iso4", "iso5", "iso6", "mp41", "mp42", "avc1", "M4V "]
        let major: String = String(bytes: bytes[8..<12], encoding: .ascii) ?? ""
        var brands: [String] = [major]
        if boxSize > 16 {
            for offset in stride(from: 16, to: boxSize, by: 4) {
                brands.append(String(bytes: bytes[offset..<(offset + 4)], encoding: .ascii) ?? "")
            }
        }
        guard major != "qt  ", brands.contains(where: { accepted.contains($0) }) else {
            throw ConversionError.invalidInput
        }
    }
}

/// AVFoundation needs a local asset. Use a random, protected temporary file
/// only for the duration of each operation, including on cancellation.
enum LocalMediaClip {
    private static var staging: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("StickerClipStaging", isDirectory: true)
    }

    static func clearStaging() {
        try? FileManager.default.removeItem(at: staging)
    }

    private static func withClip<T>(_ data: Data, operation: (URL) async throws -> T) async throws -> T {
        try Task.checkCancellation()
        guard !data.isEmpty, data.count <= 10_000_000 else { throw LocalGIFConverter.ConversionError.invalidInput }
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true,
                                                 attributes: [.protectionKey: FileProtectionType.complete])
        let url = staging.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return try await operation(url)
    }

    static func convert(_ data: Data) async throws -> Data {
        try await withClip(data) { try await LocalGIFConverter.convert($0) }
    }

    static func thumbnail(_ data: Data) async throws -> UIImage {
        try await withClip(data) { url in
            let asset = AVURLAsset(url: url, options: [AVURLAssetReferenceRestrictionsKey: NSNumber(value: UInt(0xFFFF))])
            let tracks = try await asset.load(.tracks)
            let duration = try await asset.load(.duration)
            guard tracks.count == 1, let track = tracks.first, track.mediaType == .video,
                  duration.seconds > 0, duration.seconds <= 10 else { throw LocalGIFConverter.ConversionError.unsupportedClip }
            let size = try await track.load(.naturalSize)
            guard size.width > 0, size.height > 0, size.width <= 2048, size.height <= 2048,
                  Double(size.width * size.height) * ceil(duration.seconds * 10) <= 40_000_000 else {
                throw LocalGIFConverter.ConversionError.tooMuchWork
            }
            try Task.checkCancellation()
            let generator = AVAssetImageGenerator(asset: asset)
            generator.maximumSize = CGSize(width: 240, height: 240)
            generator.appliesPreferredTrackTransform = true
            return UIImage(cgImage: try generator.copyCGImage(at: .zero, actualTime: nil))
        }
    }
}

// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import UIKit
import ImageIO
import UniformTypeIdentifiers
import Quick
import Nimble
import SessionUtilitiesKit
import SessionMessagingKit

@testable import Session
@testable import SessionUIKit

class LocalMediaLibrarySpec: AsyncSpec {
    override class func spec() {
        describe("a local media library") {
            it("preserves transparent PNG bytes, deduplicates them and survives reopening") {
                let root: URL = temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let library: LocalMediaLibrary = LocalMediaLibrary(root: root)
                let bytes: Data = png()
                let saved: LocalMediaItem = try await library.save(bytes).unwrap()
                expect(saved.kind).to(equal(.sticker))
                expect(try Data(contentsOf: saved.url)).to(equal(bytes))
                let duplicate: LocalMediaItem? = try await library.save(bytes)
                expect(duplicate).to(beNil())
                let reopened: [LocalMediaItem] = try await LocalMediaLibrary(root: root).items()
                expect(reopened).to(equal([saved]))
                expect(saved.url.lastPathComponent).to(equal("\(saved.id).png"))
                expect(try saved.url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup).to(beTrue())
            }

            it("keeps both animated GIF frames and classifies it as a GIF") {
                let root: URL = temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let bytes: Data = gif(frameCount: 2)
                let saved: LocalMediaItem = try await LocalMediaLibrary(root: root).save(bytes).unwrap()
                expect(saved.kind).to(equal(.gif))
                expect(try Data(contentsOf: saved.url)).to(equal(bytes))
                let source: CGImageSource = CGImageSourceCreateWithURL(saved.url as CFURL, nil)!
                expect(CGImageSourceGetCount(source)).to(equal(2))
            }

            it("preserves static and animated transparent WebP bytes") {
                let root: URL = temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let library: LocalMediaLibrary = LocalMediaLibrary(root: root)
                // Synthetic 2×2 RGBA fixtures generated with libwebp; no external media or identifiers.
                for (index, encoded) in webPFixtures.enumerated() {
                    let bytes: Data = Data(base64Encoded: encoded)!
                    let saved: LocalMediaItem = try await library.save(bytes).unwrap()
                    expect(saved.kind).to(equal(.sticker))
                    expect(saved.url.pathExtension).to(equal("webp"))
                    expect(try Data(contentsOf: saved.url)).to(equal(bytes))
                    let source: CGImageSource = CGImageSourceCreateWithData(bytes as CFData, nil)!
                    expect(CGImageSourceGetCount(source)).to(equal(index + 1))
                    expect(CGImageSourceCreateImageAtIndex(source, 0, nil)?.alphaInfo).toNot(equal(CGImageAlphaInfo.none))
                }
            }

            it("rejects multi-frame PNGs because Session prepares PNGs as still images") {
                let bytes = NSMutableData()
                guard let dest = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 2, nil),
                      let frame = UIImage(data: png())?.cgImage else { return fail("APNG generation failed") }
                for _ in 0..<2 {
                    CGImageDestinationAddImage(dest, frame, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: 0.1]] as CFDictionary)
                }
                guard CGImageDestinationFinalize(dest) else { return fail("APNG generation failed") }
                expect { try LocalMediaLibrary.validate(bytes as Data) }.to(throwError())
            }

            it("rejects non-image, truncated, oversized and excessive-dimension input") {
                expect { try LocalMediaLibrary.validate(Data("not an image".utf8)) }.to(throwError())
                expect { try LocalMediaLibrary.validate(png().prefix(24)) }.to(throwError())
                expect { try LocalMediaLibrary.validate(Data(repeating: 0, count: 10_000_001)) }.to(throwError())
                expect { try LocalMediaLibrary.validate(png(width: 2049)) }.to(throwError())
            }

            it("rejects animations beyond the frame budget") {
                expect { try LocalMediaLibrary.validate(gif(frameCount: 181)) }.to(throwError())
            }

            it("rejects an item pointing outside the library") {
                let root: URL = temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let library: LocalMediaLibrary = LocalMediaLibrary(root: root)
                let identifier: String = String(repeating: "a", count: 64)
                let external: URL = root.deletingLastPathComponent().appendingPathComponent("\(identifier).png")
                let item: LocalMediaItem = LocalMediaItem(id: identifier, kind: .sticker, url: external)
                do {
                    try await library.remove(item)
                    fail("Expected removal of an external item to fail")
                }
                catch { expect(error as? LocalMediaLibrary.ValidationError).toNot(beNil()) }
            }

            it("removes only the saved copy and resets the library") {
                let root: URL = temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let library: LocalMediaLibrary = LocalMediaLibrary(root: root)
                let first: LocalMediaItem = try await library.save(png()).unwrap()
                let second: LocalMediaItem = try await library.save(gif(frameCount: 2)).unwrap()
                try await library.remove(first)
                expect(FileManager.default.fileExists(atPath: first.url.path)).to(beFalse())
                let remaining: [LocalMediaItem] = try await library.items()
                expect(remaining).to(equal([second]))
                try await library.reset()
                let empty: [LocalMediaItem] = try await library.items()
                expect(empty).to(beEmpty())
            }
        }
    }

    private static let webPFixtures: [String] = [
        "UklGRh4AAABXRUJQVlA4TBEAAAAvAUAAEA8Q8x/zH4wJiOh/BAA=",
        "UklGRoYAAABXRUJQVlA4WAoAAAASAAAAAQAAAQAAQU5JTQYAAAAAAAAAAABBTk1GKgAAAAAAAAAAAAEAAAEAAGQAAAJWUDhMEQAAAC8BQAAQDxDzH/MfjAmI6H8EAEFOTUYoAAAAAAAAAAAAAQAAAQAAZAAAAlZQOEwPAAAALwFAABAHENH/AgYiov8BAA=="
    ]

    private static func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    private static func png(width: Int = 2) -> Data {
        let format: UIGraphicsImageRendererFormat = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: 2), format: format).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }

    private static func gif(frameCount: Int) -> Data {
        let data: NSMutableData = NSMutableData()
        let destination: CGImageDestination = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, frameCount, nil)!
        let image: CGImage = UIImage(data: png())!.cgImage!
        for _ in 0..<frameCount {
            CGImageDestinationAddImage(destination, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
        }
        precondition(CGImageDestinationFinalize(destination))
        return data as Data
    }
}

private extension Optional {
    func unwrap() throws -> Wrapped {
        guard let value = self else { throw NSError(domain: "LocalMediaLibrarySpec", code: 1) }
        return value
    }
}

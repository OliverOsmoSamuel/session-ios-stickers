// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import AVFoundation
import ImageIO
import Quick
import Nimble

@testable import Session

class LocalGIFConverterSpec: AsyncSpec {
    override class func spec() {
        describe("local silent MP4 conversion") {
            it("creates an animated looping GIF with the video's rotated aspect ratio") {
                let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
                defer { try? FileManager.default.removeItem(at: url) }
                try await movie(at: url, width: 640, height: 320)
                let original: Data = try Data(contentsOf: url)
                let data: Data = try await LocalGIFConverter.convert(url)
                let source: CGImageSource = CGImageSourceCreateWithData(data as CFData, nil)!
                expect(CGImageSourceGetCount(source)).to(beGreaterThan(1))
                expect(data.count).to(beLessThanOrEqualTo(10_000_000))
                let properties: [CFString: Any] = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
                expect(properties[kCGImagePropertyPixelWidth] as? Int).to(equal(240))
                expect(properties[kCGImagePropertyPixelHeight] as? Int).to(equal(480))
                let global: [CFString: Any] = CGImageSourceCopyProperties(source, nil) as? [CFString: Any] ?? [:]
                let gif: [CFString: Any]? = global[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                expect(gif?[kCGImagePropertyGIFLoopCount] as? Int).to(equal(0))
                expect(try Data(contentsOf: url)).to(equal(original))
            }

            it("rejects clips longer than ten seconds") {
                let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
                defer { try? FileManager.default.removeItem(at: url) }
                try await movie(at: url, duration: 11)
                do {
                    _ = try await LocalGIFConverter.convert(url)
                    fail("Long clip was accepted")
                } catch {
                    expect(error.localizedDescription).to(contain("10 seconds"))
                }
            }

            it("rejects fake, oversized and remote inputs without revealing their paths") {
                let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent("private-fixture-\(UUID().uuidString).mp4")
                defer { try? FileManager.default.removeItem(at: url) }
                for data in [Data("not a movie".utf8), Data(repeating: 0, count: 10_000_001)] {
                    try data.write(to: url)
                    do {
                        _ = try await LocalGIFConverter.convert(url)
                        fail("Invalid media was accepted")
                    } catch {
                        expect(error.localizedDescription).toNot(contain(url.path))
                    }
                }
                do {
                    _ = try await LocalGIFConverter.convert(URL(string: "https://example.invalid/private.mp4")!)
                    fail("Remote media was accepted")
                } catch {
                    expect(error.localizedDescription).toNot(contain("example.invalid"))
                }
            }
        }
    }

    private static func movie(at url: URL, width: Int = 64, height: Int = 32, duration: Double = 1) async throws {
        let writer: AVAssetWriter = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input: AVAssetWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ])
        input.transform = CGAffineTransform(rotationAngle: .pi / 2)
        let adaptor: AVAssetWriterInputPixelBufferAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        writer.add(input)
        guard writer.startWriting() else { throw fixtureError() }
        writer.startSession(atSourceTime: .zero)
        for index in 0..<6 {
            var buffer: CVPixelBuffer?
            guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32ARGB, nil, &buffer) == kCVReturnSuccess,
                  let pixelBuffer: CVPixelBuffer = buffer else { throw fixtureError() }
            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            if let address: UnsafeMutableRawPointer = CVPixelBufferGetBaseAddress(pixelBuffer) {
                memset(address, index.isMultiple(of: 2) ? 0xFF : 0x44, CVPixelBufferGetBytesPerRow(pixelBuffer) * height)
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
            var waits: Int = 0
            while !input.isReadyForMoreMediaData {
                guard waits < 200, writer.status == .writing else { throw fixtureError() }
                try await Task.sleep(nanoseconds: 10_000_000)
                waits += 1
            }
            guard adaptor.append(pixelBuffer, withPresentationTime: CMTime(seconds: Double(index) * duration / 6, preferredTimescale: 600)) else { throw fixtureError() }
        }
        writer.endSession(atSourceTime: CMTime(seconds: duration, preferredTimescale: 600))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw fixtureError() }
    }

    private static func fixtureError() -> Error {
        NSError(domain: "LocalGIFConverterSpec", code: 1)
    }
}

// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import Foundation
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
                try rotated.write(to: url)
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
                try overlong.write(to: url)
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

    // Synthetic H.264 clips avoid relying on a hardware encoder in the test runner.
    // Blue 640 x 320, 90° display rotation, white square after half a second.
    private static let rotated = Data(base64Encoded: """
        AAAAIGZ0eXBpc29tAAACAGlzb21pc28yYXZjMW1wNDEAAAAIZnJlZQAAAX1tZGF0AAAAXGWIhAAS//7oyfzLLXnmdRqJlloPlacc
        wj0dMOr1HKPkNoxF5REMAAADAAADAAADAMADoCxpdZEA3XgAAAZIANeEtCah1BcBqB3igjqFMIAQAAADAAADAAADABHRAAAAokGa
        JGxBD/6qVQD9SbwAjK3QjnYlNrXIQb7/t68iIyQBVGdjJO4sAKuIErJ3uI4fF/vN9x7rWciI/TW6ba/9IekU1vd2/Tp/y4NBXGHM
        1HLKrUHyLZAuxOLC++RG7wJ5UTAltB6f/P4qrnFFI9l7DyaF81DuSQ1+BPWm/9a/pf2qjeNBhdcLcFhNKxIz+wIfjXKKhWJTe4QT
        Gj6lU6qXGEAUkAAAAB5BnkJ4gh8APZHWyL8FWTLgRfSeiQhCqjjsDu9wBN0AAAANAZ5hdEP/AAADAAAG9AAAAB4BnmNqQ/8AgqDS
        DgWGmOgqPjqW/tpFSkR7QPrAEHEAAAAWQZplSahBaJlMCH///qmWAAADAAATsQAAA4Ntb292AAAAbG12aGQAAAAAAAAAAAAAAAAA
        ADAAAAAwAAABAAABAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAAAAAAAACAAACrXRyYWsAAABcdGtoZAAAAAMAAAAAAAAAAAAAAAEAAAAAAAAwAAAAAAAAAAAAAAAAAAAAAAAAAAAA//8A
        AAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAEAAAAACgAAAAUAAAAAAACRlZHRzAAAAHGVsc3QAAAAAAAAAAQAAMAAAABAAAAEAAAAA
        AiVtZGlhAAAAIG1kaGQAAAAAAAAAAAAAAAAAADAAAAAwAFXEAAAAAAAtaGRscgAAAAAAAAAAdmlkZQAAAAAAAAAAAAAAAFZpZGVv
        SGFuZGxlcgAAAAHQbWluZgAAABR2bWhkAAAAAQAAAAAAAAAAAAAAJGRpbmYAAAAcZHJlZgAAAAAAAAABAAAADHVybCAAAAABAAAB
        kHN0YmwAAADAc3RzZAAAAAAAAAABAAAAsGF2YzEAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAACgAFAAEgAAABIAAAAAAAAAAEVTGF2
        YzYzLjI0LjEwMCBsaWJ4MjY0AAAAAAAAAAAAAAAY//8AAAA2YXZjQwFkABb/4QAZZ2QAFqzZQKApsBEAAAMAAQAAAwAMDxYtlgEA
        Bmjr48siwP34+AAAAAAQcGFzcAAAAAEAAAABAAAAFGJ0cnQAAAAAAAALqAAAC6gAAAAYc3R0cwAAAAAAAAABAAAABgAACAAAAAAU
        c3RzcwAAAAAAAAABAAAAAQAAAEBjdHRzAAAAAAAAAAYAAAABAAAQAAAAAAEAACgAAAAAAQAAEAAAAAABAAAAAAAAAAEAAAgAAAAA
        AQAAEAAAAAAcc3RzYwAAAAAAAAABAAAAAQAAAAYAAAABAAAALHN0c3oAAAAAAAAAAAAAAAYAAABgAAAApgAAACIAAAARAAAAIgAA
        ABoAAAAUc3RjbwAAAAAAAAABAAAAMAAAAGJ1ZHRhAAAAWm1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAG1kaXJhcHBsAAAAAAAAAAAA
        AAAALWlsc3QAAAAlqXRvbwAAAB1kYXRhAAAAAQAAAABMYXZmNjMuMTYuMTAw
        """, options: .ignoreUnknownCharacters)!
    // Eleven seconds of green at 64 x 64.
    private static let overlong = Data(base64Encoded: """
        AAAAIGZ0eXBpc29tAAACAGlzb21pc28yYXZjMW1wNDEAAAAIZnJlZQAAAMxtZGF0AAAAKWWIhAAX//7ugr4FNs0QPwbKQsZQs3Pj
        qgvTQvp0O6lRCtigFvVOqhmBAAAAC0GaJGxBf/7apqNAAAAACUGeQniC3wBfQQAAAAkBnmF0QV8AdEAAAAAJAZ5jakFfAHRBAAAA
        EUGaaEmoQWiZTAgv//7apqNBAAAAC0GehkURLBb/AF9BAAAACQGepXRBXwB0QQAAAAkBnqdqQV8AdEAAAAASQZqqSahBbJlMFEwV
        //7WpZtAAAAACQGeyWpBXwB0QQAAA75tb292AAAAbG12aGQAAAAAAAAAAAAAAAAAAAPoAAAq+AABAAABAAAAAAAAAAAAAAAAAQAA
        AAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAAC6HRyYWsAAABcdGto
        ZAAAAAMAAAAAAAAAAAAAAAEAAAAAAAAq+AAAAAAAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAA
        AAAAQAAAAEAAAAAAACRlZHRzAAAAHGVsc3QAAAAAAAAAAQAAKvgAAIAAAAEAAAAAAmBtZGlhAAAAIG1kaGQAAAAAAAAAAAAAAAAA
        AEAAAALAAFXEAAAAAAAtaGRscgAAAAAAAAAAdmlkZQAAAAAAAAAAAAAAAFZpZGVvSGFuZGxlcgAAAAILbWluZgAAABR2bWhkAAAA
        AQAAAAAAAAAAAAAAJGRpbmYAAAAcZHJlZgAAAAAAAAABAAAADHVybCAAAAABAAABy3N0YmwAAAC/c3RzZAAAAAAAAAABAAAAr2F2
        YzEAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAQABAAEgAAABIAAAAAAAAAAEVTGF2YzYzLjI0LjEwMCBsaWJ4MjY0AAAAAAAAAAAA
        AAAY//8AAAA1YXZjQwFkAAr/4QAYZ2QACqzZRCbARAAAAwAEAAADAAg8SJZYAQAGaOvjyyLA/fj4AAAAABBwYXNwAAAAAQAAAAEA
        AAAUYnRydAAAAAAAAACOAAAAAAAAABhzdHRzAAAAAAAAAAEAAAALAABAAAAAABRzdHNzAAAAAAAAAAEAAAABAAAAaGN0dHMAAAAA
        AAAACwAAAAEAAIAAAAAAAQABQAAAAAABAACAAAAAAAEAAAAAAAAAAQAAQAAAAAABAAFAAAAAAAEAAIAAAAAAAQAAAAAAAAABAABA
        AAAAAAEAAMAAAAAAAQAAQAAAAAAcc3RzYwAAAAAAAAABAAAAAQAAAAsAAAABAAAAQHN0c3oAAAAAAAAAAAAAAAsAAAAtAAAADwAA
        AA0AAAANAAAADQAAABUAAAAPAAAADQAAAA0AAAAWAAAADQAAABRzdGNvAAAAAAAAAAEAAAAwAAAAYnVkdGEAAABabWV0YQAAAAAA
        AAAhaGRscgAAAAAAAAAAbWRpcmFwcGwAAAAAAAAAAAAAAAAtaWxzdAAAACWpdG9vAAAAHWRhdGEAAAABAAAAAExhdmY2My4xNi4x
        MDA=
        """, options: .ignoreUnknownCharacters)!
}

// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import Foundation
import UIKit
import UniformTypeIdentifiers
import Quick
import Nimble
import ZIPFoundation

@testable import Session

class LocalMediaImporterSpec: AsyncSpec {
    override class func spec() {
        describe("local media batch intake") {
            it("opens a shared ZIP for local confirmation and shows added media beside existing items") {
                try await checkShare(cancel: false)
            }

            it("discards a shared export on Cancel without saving anything") {
                try await checkShare(cancel: true)
            }

            it("checks generic shares by signature and never routes malformed ZIPs to a recipient") {
                let root = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let url = try zip(root, entries: [("reaction.webp", webp)])
                let provider = NSItemProvider(item: try Data(contentsOf: url) as NSData, typeIdentifier: UTType.data.identifier)
                expect(SharedExport.provider(in: [provider]) === provider).to(beTrue())
                let batch = try await SharedExport.load(provider)
                expect(batch.candidates.map { $0.data }).to(equal([webp]))
                let regular = NSItemProvider(item: webp as NSData, typeIdentifier: UTType.data.identifier)
                do {
                    _ = try await SharedExport.load(regular)
                    fail("Ordinary file should return to the normal share path")
                } catch SharedExport.Routing.ordinaryFile {}
                regular.suggestedName = "broken.zip"
                do {
                    _ = try await SharedExport.load(regular)
                    fail("Malformed ZIP must fail closed")
                } catch is LocalMediaImporter.ImportError {}
                regular.suggestedName = "_chat.txt"
                do {
                    _ = try await SharedExport.load(regular)
                    fail("Text-only export must be rejected")
                } catch SharedExport.Routing.missingMedia {}
            }

            it("routes ZIPs before sending and leaves ordinary images and web links alone") {
                let image = NSItemProvider(item: png as NSData, typeIdentifier: UTType.png.identifier)
                let link = NSItemProvider(item: NSURL(string: "https://example.org")!, typeIdentifier: UTType.url.identifier)
                let archive = NSItemProvider(item: png as NSData, typeIdentifier: UTType.zip.identifier)
                expect(SharedExport.provider(in: [image, link])).to(beNil())
                expect(SharedExport.provider(in: [image, archive]) === archive).to(beTrue())
                image.suggestedName = "Export.ZIP"
                expect(SharedExport.provider(in: [image]) === image).to(beTrue())
            }

            it("scans only selected exports, skips links and ignores ordinary photos and videos") {
                let root = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let folder = root.appendingPathComponent("export", isDirectory: true)
                let nested = folder.appendingPathComponent("Media", isDirectory: true)
                try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
                let outside = root.appendingPathComponent("outside.webp")
                try webp.write(to: outside)
                try FileManager.default.createSymbolicLink(at: nested.appendingPathComponent("link.webp"), withDestinationURL: outside)
                try webp.write(to: nested.appendingPathComponent("_chat.txt"))
                try webp.write(to: nested.appendingPathComponent("video.mp4"))
                try png.write(to: nested.appendingPathComponent("photo.png"))
                try png.write(to: nested.appendingPathComponent("spoof.webp"))
                try png.write(to: nested.appendingPathComponent("STK-sample.png"))
                _ = try zip(folder, entries: [("reaction.webp", webp), ("_chat.txt", webp)])
                let batch = try await LocalMediaImporter.load([folder], whatsApp: true)
                expect(batch.candidates.count).to(equal(2))
                expect(batch.candidates.map { $0.data }).to(contain(webp, png))
                expect(batch.skipped.values.reduce(0, +)).to(equal(6))
                let manual = try await LocalMediaImporter.load([folder])
                expect(manual.candidates).to(beEmpty())
            }

            it("accepts several WhatsApp ZIPs together without admitting unrelated archive media") {
                let root = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let first = try zip(root, entries: [("a.webp", webp), ("_chat.txt", webp)])
                let copy = root.appendingPathComponent("other.zip")
                try FileManager.default.copyItem(at: first, to: copy)
                let batch = try await LocalMediaImporter.load([first, copy], whatsApp: true)
                expect(batch.candidates.map { $0.data }).to(equal([webp, webp]))
                expect(batch.skipped["Unrelated file"]).to(equal(2))
            }

            it("validates explicitly selected files by content and never returns their names") {
                let root: URL = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let url: URL = root.appendingPathComponent("private-name.bin")
                try webp.write(to: url)
                let batch: LocalMediaBatch = try await LocalMediaImporter.load([url])
                expect(batch.candidates.count).to(equal(1))
                expect(batch.candidates.first?.data).to(equal(webp))
                expect(batch.candidates.first?.kind).to(equal(.sticker))
                expect(batch.candidates.first?.isClip).to(beFalse())
                expect(batch.skipped).to(beEmpty())
            }

            it("offers WebP and GIF plus sticker-named PNG while ignoring transcripts and ordinary photos") {
                let root: URL = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let url: URL = try zip(root, entries: [
                    ("Media/reaction.webp", webp), ("_chat.txt", Data("private transcript".utf8)),
                    ("Media/photo.png", png), ("Media/STK-20261214-WA0001.png", png)
                ])
                let batch: LocalMediaBatch = try await LocalMediaImporter.load([url])
                expect(batch.candidates.count).to(equal(2))
                expect(batch.candidates.allSatisfy { !$0.isClip && $0.kind == .sticker }).to(beTrue())
                expect(batch.skipped.values.reduce(0, +)).to(equal(2))
            }

            it("rejects archive traversal, backslash, absolute, drive, nested and link paths") {
                let root: URL = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let url: URL = try zip(root, entries: [
                    ("../escape.webp", webp), ("/absolute.webp", webp), ("C:/drive.webp", webp),
                    ("Media\\reaction.webp", webp), ("nested.zip", Data([0x50, 0x4b, 3, 4]))
                ], symlink: true)
                let batch: LocalMediaBatch = try await LocalMediaImporter.load([url])
                expect(batch.candidates).to(beEmpty())
                expect(batch.skipped.values.reduce(0, +)).to(equal(6))
                expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("escape.webp").path)).to(beFalse())
            }

            it("rejects invalid content and clips with spoofed MP4 names") {
                let root: URL = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let url: URL = try zip(root, entries: [("bad.webp", Data([1, 2, 3])), ("VID-GIF-bad.mp4", Data("not an MP4".utf8))])
                let batch: LocalMediaBatch = try await LocalMediaImporter.load([url])
                expect(batch.candidates).to(beEmpty())
                expect(batch.skipped.values.reduce(0, +)).to(equal(2))
            }

            it("offers only GIF-marked archive MP4s and explicitly chosen MP4s for later conversion") {
                let root: URL = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                // Signature-only fixture: conversion must still reject absent video/duration/audio metadata.
                let clip: Data = Data([0,0,0,24]) + Data("ftypisom".utf8) + Data([0,0,0,0]) + Data("isommp42".utf8)
                let archive: URL = try zip(root, entries: [("VID-GIF-1.mp4", clip), ("VID-1.mp4", clip)])
                let direct: URL = root.appendingPathComponent("selected.mp4")
                try clip.write(to: direct)
                let batch: LocalMediaBatch = try await LocalMediaImporter.load([archive, direct])
                expect(batch.candidates.count).to(equal(2))
                expect(batch.candidates.allSatisfy { $0.isClip && $0.kind == .gif }).to(beTrue())
                expect(batch.skipped.values.reduce(0, +)).to(equal(1))
            }

            it("does not accept bytes with a bad archive CRC") {
                let root: URL = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let url: URL = try zip(root, entries: [("reaction.webp", webp)])
                var bytes: Data = try Data(contentsOf: url)
                let range: Range<Data.Index> = bytes.range(of: webp)!
                bytes[range.lowerBound + webp.count - 1] ^= 1
                try bytes.write(to: url)
                let batch: LocalMediaBatch = try await LocalMediaImporter.load([url])
                expect(batch.candidates).to(beEmpty())
                expect(batch.skipped.values.reduce(0, +)).to(equal(1))
            }

            it("caps offered candidates at 100 without deduplicating before confirmation") {
                let root: URL = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let entries: [(String, Data)] = (0..<101).map { ("reaction-\($0).webp", webp) }
                let url: URL = try zip(root, entries: entries)
                let batch: LocalMediaBatch = try await LocalMediaImporter.load([url])
                expect(batch.candidates.count).to(equal(100))
                expect(batch.skipped["Candidate limit"]).to(equal(1))
            }

            it("rejects encrypted entries instead of silently stopping ZIP iteration") {
                let root: URL = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let url: URL = try zip(root, entries: [("reaction.webp", webp)])
                var bytes: Data = try Data(contentsOf: url)
                let central: Data.Index = bytes.range(of: Data([0x50, 0x4b, 0x01, 0x02]))!.lowerBound
                bytes[central + 8] |= 1
                try bytes.write(to: url)
                do {
                    _ = try await LocalMediaImporter.load([url])
                    fail("Expected encrypted archive rejection")
                }
                catch { expect(error as? LocalMediaImporter.ImportError).toNot(beNil()) }
            }

            it("limits each candidate before reading its full contents") {
                let root: URL = try temporaryRoot()
                defer { try? FileManager.default.removeItem(at: root) }
                let url: URL = root.appendingPathComponent("too-large.webp")
                try Data(repeating: 0, count: 10_000_001).write(to: url)
                let batch: LocalMediaBatch = try await LocalMediaImporter.load([url])
                expect(batch.candidates).to(beEmpty())
                expect(batch.skipped.values.reduce(0, +)).to(equal(1))
            }
        }
    }

    private static let webp: Data = Data(base64Encoded: "UklGRh4AAABXRUJQVlA4TBEAAAAvAUAAEA8Q8x/zH4wJiOh/BAA=")!
    private static let png: Data = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAF0lEQVR4nAXBAQEAAAjDIG7/zhNE4TB4K/0DAeaNYUIAAAAASUVORK5CYII=")!

    @MainActor
    private static func checkShare(cancel: Bool) async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try zip(root, entries: [
            ("reaction.webp", webp), ("again.webp", webp), ("_chat.txt", webp),
            ("photo.png", png), ("../out.webp", webp)
        ])
        let provider = NSItemProvider()
        provider.registerFileRepresentation(forTypeIdentifier: UTType.zip.identifier,
                                             fileOptions: [], visibility: .all) { reply in
            reply(archive, false, nil)
            return nil
        }
        let group = root.appendingPathComponent("group", isDirectory: true)
        let app = LocalMediaLibrary(root: root.appendingPathComponent("private", isDirectory: true), sharedRoot: group)
        _ = try await app.save(png)
        var done = false
        let screen = SharedExportController(provider: provider, library: LocalMediaLibrary(root: group)) { done = true }
        screen.loadViewIfNeeded()
        for _ in 0..<150 where !screen.addButton.isEnabled { try await Task.sleep(nanoseconds: 30_000_000) }
        guard screen.addButton.isEnabled else { return fail("A shared ZIP should be ready for confirmation") }
        expect(screen.addButton.currentTitle).to(equal("Add 1 to my library"))
        expect(FileManager.default.fileExists(atPath: group.path)).to(beFalse())
        if cancel {
            screen.closeButton.sendActions(for: .touchUpInside)
            expect(done).to(beTrue())
            expect(FileManager.default.fileExists(atPath: group.path)).to(beFalse())
            return
        }
        screen.addButton.sendActions(for: .touchUpInside)
        for _ in 0..<150 where screen.closeButton.currentTitle != "Done" { try await Task.sleep(nanoseconds: 30_000_000) }
        expect(screen.closeButton.currentTitle).to(equal("Done"))
        let items = try await app.items()
        expect(items.count).to(equal(2))
        let names = try FileManager.default.contentsOfDirectory(atPath: group.path)
        expect(names.count).to(equal(1))
        guard let imported = items.first(where: { $0.url.pathExtension == "webp" }) else { return fail("Missing shared item") }
        expect(try Data(contentsOf: imported.url)).to(equal(webp))
        let duplicate = try await app.save(webp)
        expect(duplicate).to(beNil())
        try await app.remove(imported)
        let after = try await app.items()
        expect(after.count).to(equal(1))
        _ = try await LocalMediaLibrary(root: group).save(webp)
        try await app.reset()
        expect(FileManager.default.fileExists(atPath: group.path)).to(beFalse())
    }

    private static func temporaryRoot() throws -> URL {
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func zip(_ root: URL, entries: [(String, Data)], symlink: Bool = false) throws -> URL {
        let url: URL = root.appendingPathComponent("synthetic.zip")
        let archive: Archive = try Archive(url: url, accessMode: .create)
        for (path, data) in entries {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { position, size in
                data.subdata(in: Int(position)..<min(data.count, Int(position) + size))
            }
        }
        if symlink {
            let target: Data = Data("../../outside".utf8)
            try archive.addEntry(with: "link.webp", type: .symlink, uncompressedSize: Int64(target.count)) { _, _ in target }
        }
        return url
    }
}

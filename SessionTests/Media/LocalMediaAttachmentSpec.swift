// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import UIKit
import XCTest
import AVKit
import TestUtilities
import Quick
import Nimble
import SessionUtilitiesKit
import SessionMessagingKit
import UniformTypeIdentifiers
@testable import Session
@testable import SessionUIKit

class LocalMediaAttachmentSpec: AsyncSpec {
    override class func spec() {
        it("opens the local gallery tabs and reaches single sticker review from the Files callback") {
            try await testPicker()
        }

        it("routes both Giphy operations by tab and encodes the query as one value") {
            for (kind, catalog) in [(LocalMediaKind.gif, "gifs"), (.sticker, "stickers")] {
                let term = "happy & sad + #1"
                let search = GiphyAPI.endpoint(for: kind, query: term)
                expect(search?.path).to(equal("/v1/" + catalog + "/search"))
                let components = search.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
                expect(components?.queryItems?.first(where: { $0.name == "q" })?.value).to(equal(term))
                expect(GiphyAPI.endpoint(for: kind, query: nil)?.path).to(equal("/v1/" + catalog + "/trending"))
            }
        }

        it("opens the WhatsApp guide and accepts a saved export through its fallback") {
            try await testWhatsAppMenu()
        }

        it("keeps the notification switch local, persistent and independent of remote push") {
            let suite = "SessionStickersTests." + UUID().uuidString
            guard let store = UserDefaults(suiteName: suite) else { return fail("No test defaults") }
            defer { store.removePersistentDomain(forName: suite) }
            let deps = TestDependencies { $0.set(defaults: .standard, to: store) }
            expect(ForkAlerts.enabled(using: deps)).to(beTrue())
            ForkAlerts.save(enabled: false, using: deps)
            let reopened = TestDependencies { $0.set(defaults: .standard, to: UserDefaults(suiteName: suite)!) }
            expect(ForkAlerts.enabled(using: reopened)).to(beFalse())
            expect(ForkAlerts.badge(9, using: reopened)).to(equal(0))
            ForkAlerts.save(enabled: true, using: reopened)
            expect(ForkAlerts.enabled(using: deps)).to(beTrue())
            expect(ForkAlerts.badge(9, using: deps)).to(equal(9))
            expect(deps[defaults: .standard, key: .isUsingFullAPNs]).to(beFalse())
        }

        it("prepares independent repeat sends and round trips through Session attachment crypto") {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let library = LocalMediaLibrary(root: root)
            let bytes = Data(base64Encoded: "UklGRh4AAABXRUJQVlA4TBEAAAAvAUAAEA8Q8x/zH4wJiOh/BAA=")!
            guard let item = try await library.save(bytes) else { return fail("Missing sticker") }
            let dependencies = Dependencies.createEmpty()
            let previousConfig = SNUIKit.config
            defer { SNUIKit.config = previousConfig }
            await MainActor.run { SNUIKit.config = SessionSNUIKitConfig(using: dependencies) }
            dependencies.mutate(cache: .general) { $0.setSecretKey(ed25519SecretKey: [UInt8](repeating: 0x42, count: 32)) }
            let first = try await item.pendingAttachment(using: dependencies)
            let second = try await item.pendingAttachment(using: dependencies)
            expect(first.utType).to(equal(UTType.webP))
            expect(first.sourceFilename).to(equal("sticker.webp"))
            try await library.remove(item)
            for attachment in [first, second] {
                guard case .media(.data(_, let data)) = attachment.source else { return fail("Expected independent media") }
                let encrypted = try dependencies[singleton: .crypto].tryGenerate(.encryptAttachment(plaintext: data, domain: .attachment))
                expect(encrypted.ciphertext).notTo(equal(bytes))
                let restored = try dependencies[singleton: .crypto].tryGenerate(.decryptAttachment(ciphertext: encrypted.ciphertext, key: encrypted.encryptionKey))
                expect(restored).to(equal(bytes))
            }
        }
    }

    @MainActor
    private static func testWhatsAppMenu() async throws {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("export", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let bytes = Data(base64Encoded: "UklGRh4AAABXRUJQVlA4TBEAAAAvAUAAEA8Q8x/zH4wJiOh/BAA=")!
        try bytes.write(to: source.appendingPathComponent("one.webp"))
        try bytes.write(to: source.appendingPathComponent("two.webp"))
        try bytes.write(to: source.appendingPathComponent("_chat.txt"))
        let library = LocalMediaLibrary(root: root.appendingPathComponent("library", isDirectory: true))
        let gallery = LocalMediaGallery(library: library, onSearch: { _, _ in fail("No online search") }) { _ in fail("No send") }
        let navigation = UINavigationController(rootViewController: gallery)
        window.rootViewController = navigation
        window.isHidden = false
        defer {
            navigation.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
        }
        gallery.loadViewIfNeeded()
        window.layoutIfNeeded()
        for _ in 0..<100 where gallery.view.window == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        guard let action = gallery.navigationItem.rightBarButtonItem?.menu?.children.first as? UIAction else {
            return fail("Missing WhatsApp menu item")
        }
        let whatsapp = UIButton(type: .system, primaryAction: action)
        whatsapp.sendActions(for: .primaryActionTriggered)
        for _ in 0..<100 where gallery.presentedViewController == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        guard let guide = gallery.presentedViewController as? WhatsAppImportGuide else {
            return fail("WhatsApp must show the guided transfer first")
        }
        guide.loadViewIfNeeded()
        expect(guide.openButton.currentTitle).to(equal("Open WhatsApp"))
        func visibleText(_ view: UIView) -> [String] {
            guard !view.isHidden else { return [] }
            if let label = view as? UILabel, let text = label.text { return [text] }
            return view.subviews.flatMap { visibleText($0) }
        }
        let guideText = visibleText(guide.view).joined(separator: " ")
        for phrase in ["Groups in common", "Export chat", "Clear chat", "With selected media…",
                       "Stickers", "Photos", "Videos", "Audio", "Documents", "Session Stickers", "More"] {
            expect(guideText).to(contain(phrase))
        }
        expect(guideText).notTo(contain("Attach Media"))
        for _ in 0..<100 where guide.isBeingPresented { try await Task.sleep(nanoseconds: 50_000_000) }
        guide.view.layoutIfNeeded()
        func illustrations(_ view: UIView) -> [UIView] {
            if view.accessibilityIdentifier?.hasSuffix("Example") == true { return [view] }
            return view.subviews.flatMap { illustrations($0) }
        }
        let examples = illustrations(guide.view)
        expect(examples.count).to(equal(2))
        expect(examples.allSatisfy { !$0.isUserInteractionEnabled && $0.accessibilityLabel != nil && $0.bounds.height > 0 }).to(beTrue())
        expect(guide.openButton.frame.maxY).to(beLessThanOrEqualTo(guide.view.bounds.maxY))
        XCTContext.runActivity(named: "WhatsApp guide") { activity in
            let renderer = UIGraphicsImageRenderer(bounds: guide.view.bounds)
            let preview = renderer.image { context in guide.view.layer.render(in: context.cgContext) }
            let image = XCTAttachment(image: preview)
            image.name = "WhatsApp guide"
            image.lifetime = .keepAlways
            activity.add(image)
        }
        expect(guideText).to(contain("scroll to the bottom"))
        guide.watchButton.sendActions(for: .touchUpInside)
        for _ in 0..<120 where guide.presentedViewController == nil || guide.presentedViewController?.isBeingPresented == true {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard let viewer = guide.presentedViewController as? AVPlayerViewController,
              let player = viewer.player, let item = player.currentItem,
              let asset = item.asset as? AVURLAsset else { return fail("Missing walkthrough player") }
        expect(asset.url.isFileURL).to(beTrue())
        expect(asset.url.lastPathComponent).to(equal("WhatsAppGuide.mp4"))
        let duration = try await asset.load(.duration)
        expect(duration.seconds).to(beCloseTo(30, within: 0.1))
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        expect(audioTracks).to(beEmpty())
        for _ in 0..<120 where player.currentTime().seconds < 0.05 {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        expect(player.currentTime().seconds).to(beGreaterThan(0))
        player.pause()
        await withCheckedContinuation { completion in
            viewer.dismiss(animated: false) { completion.resume() }
        }
        var requested: URL?
        guide.launch = { url, completion in requested = url; completion(false) }
        guide.openButton.sendActions(for: .touchUpInside)
        expect(requested?.absoluteString).to(equal("whatsapp://"))
        expect(guide.openButton.isEnabled).to(beTrue())
        guide.savedButton.sendActions(for: .touchUpInside)
        for _ in 0..<120 where !(gallery.presentedViewController is UIDocumentPickerViewController) {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard let picker = gallery.presentedViewController as? UIDocumentPickerViewController else {
            return fail("Expected a picker for a saved export")
        }
        expect(picker.allowsMultipleSelection).to(beTrue())
        for _ in 0..<100 where picker.isBeingPresented { try await Task.sleep(nanoseconds: 50_000_000) }
        gallery.documentPicker(picker, didPickDocumentsAt: [source])
        for _ in 0..<200 {
            if let summary = gallery.presentedViewController as? UIAlertController {
                expect(summary.title).to(equal("Import summary"))
                expect(summary.message).to(contain("Imported 1 · Duplicates 1 · Failed 0 · Skipped 1"))
                let items = try await library.items()
                expect(items.count).to(equal(1))
                expect(items.first?.kind).to(equal(.sticker))
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        fail("Expected an automatic import without a second confirmation")
    }

    @MainActor
    private static func testPicker() async throws {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
        var searches: [LocalMediaKind] = []
        let gallery = LocalMediaGallery(onSearch: { _, kind in searches.append(kind) }) { _ in
            fail("Review must not send a sticker")
        }
        let navigation = UINavigationController(rootViewController: gallery)
        window.rootViewController = navigation
        window.isHidden = false
        defer {
            navigation.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
        }
        gallery.loadViewIfNeeded()
        window.layoutIfNeeded()
        for _ in 0..<100 where gallery.view.window == nil {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard gallery.view.window != nil else { return fail("Gallery not attached to the test window") }
        gallery.view.layoutIfNeeded()
        guard let tabs = gallery.view.subviews.compactMap({ $0 as? UISegmentedControl }).first,
              let button = gallery.navigationItem.rightBarButtonItem,
              let actions = button.menu?.children as? [UIAction],
              actions.count == 2 else { return fail("Missing import menu") }
        expect(actions[0].title).to(beginWith("WhatsApp"))
        expect(actions[1].title).to(equal("Files"))
        expect(gallery.documentPicker(forWhatsApp: true).allowsMultipleSelection).to(beTrue())
        expect(tabs.titleForSegment(at: 0)).to(equal("Stickers"))
        expect(tabs.titleForSegment(at: 1)).to(equal("GIFs"))
        guard let search = gallery.view.subviews.compactMap({ $0 as? UIButton }).first(where: {
            $0.accessibilityIdentifier == "searchGiphy"
        }) else { return fail("Missing Giphy action") }
        expect(searches).to(beEmpty())
        search.sendActions(for: .touchUpInside)
        expect(searches).to(equal([.sticker]))
        tabs.selectedSegmentIndex = 1
        tabs.sendActions(for: .valueChanged)
        expect(searches).to(equal([.sticker]))
        search.sendActions(for: .touchUpInside)
        expect(searches).to(equal([.sticker, .gif]))
        expect(button.isEnabled).to(beTrue())
        let files = UIButton(type: .system, primaryAction: actions[1])
        files.sendActions(for: .primaryActionTriggered)
        for _ in 0..<100 where gallery.presentedViewController == nil {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard let picker = gallery.presentedViewController as? UIDocumentPickerViewController else {
            return fail("Import must present Files")
        }
        expect(picker.allowsMultipleSelection).to(beTrue())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".webp")
        defer { try? FileManager.default.removeItem(at: url) }
        let bytes = Data(base64Encoded: "UklGRh4AAABXRUJQVlA4TBEAAAAvAUAAEA8Q8x/zH4wJiOh/BAA=")!
        try bytes.write(to: url)
        for _ in 0..<100 where picker.isBeingPresented { try await Task.sleep(nanoseconds: 50_000_000) }
        gallery.documentPicker(picker, didPickDocumentsAt: [url])
        for _ in 0..<160 {
            if let preview = gallery.presentedViewController as? UINavigationController,
               preview.topViewController?.navigationItem.rightBarButtonItem?.accessibilityIdentifier == "confirmLocalMediaImport" {
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        fail("Sticker review did not appear")
    }
}

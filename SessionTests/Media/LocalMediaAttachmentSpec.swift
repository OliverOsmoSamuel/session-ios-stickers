// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import UIKit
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
              let selector = button.action else { return fail("Missing gallery controls") }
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
        guard UIApplication.shared.sendAction(selector, to: button.target, from: button, for: nil) else {
            return fail("Import action not delivered")
        }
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

// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import Foundation
import Quick
import Nimble
import SessionUtilitiesKit
import SessionMessagingKit
import UniformTypeIdentifiers
@testable import Session
@testable import SessionUIKit

class LocalMediaAttachmentSpec: AsyncSpec {
    override class func spec() {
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
}

// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import Foundation
import UniformTypeIdentifiers
import SessionMessagingKit
import SessionNetworkingKit
import SessionUtilitiesKit
import SessionUIKit

extension LocalMediaItem {
    /// Copy the bytes into the same kind of attachment as pasted media. Approval and
    /// retries must not depend on the lifetime of the saved item or its provider.
    func pendingAttachment(using dependencies: Dependencies) async throws -> PendingAttachment {
        let data = try Data(contentsOf: url)
        guard try LocalMediaLibrary.validate(data) == kind,
              let type = UTType(filenameExtension: url.pathExtension) else {
            throw AttachmentError.invalidMediaSource
        }
        let attachment = PendingAttachment(
            source: .media(.data(UUID().uuidString, data)),
            utType: type,
            sourceFilename: (kind == .gif ? "animation.gif" : "sticker." + url.pathExtension),
            using: dependencies
        )
        guard attachment.utType == type else { throw AttachmentError.invalidMediaSource }
        try attachment.ensureExpectedEncryptedSize(logCat: .media, maxFileSize: Network.maxFileSize, using: dependencies)
        return attachment
    }
}

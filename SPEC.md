# Local stickers and GIFs for an unofficial Session iOS fork · v1

## Goal

Let people on iPhone 12 and iPhone 16 reuse their own reactions from Files in Session chats, with ordinary Session recipients. Prove the path with one local sticker before adding batches. Start from Session Technology Foundation [2.15.8](https://github.com/session-foundation/session-ios/releases/tag/2.15.8), commit `55ff78ff67d52fefe2751abec5e288d7f65e463d`. Preserve the GPLv3 license, history, credits and notices.

## Experience and acceptance

1. In an eligible conversation tap **+ → Stickers and GIFs**. One smile button opens **Stickers** and **GIFs** tabs. Both show saved items and Import. Only an explicit online search uses Session’s Giphy consent flow and opens the selected catalog. Cancelling online search returns to the local picker.
2. Select a WebP or PNG from Files. Show it in Stickers after confirmation, even after relaunch. Tap it to open normal Session attachment approval, cancel without sending or press Send. Preserve draft, quoting, upload permissions and size rules. Removing the saved item must leave sent history and the original file alone.
3. Support static and animated WebP including transparency, PNG stickers, and actual GIFs in GIFs. Show motion for animated items and verify transparency against contrasting backgrounds. Where a format fails, report that fact. Never silently flatten an animation.
4. Choose WhatsApp to open the illustrated guide and optional offline walkthrough. In WhatsApp choose Export chat → With selected media… and keep Stickers enabled. Use More in the Share menu and scroll down to Session Stickers. Confirm Add once. For previously saved ZIPs or folders, keep the automatic import fallback. Choose Files to preview candidates and select individual items before saving. Show import, duplicate and skip counts with reasons. Keep the source under user control. Explain that the original ZIP still contains chat data.
5. Offer short silent MP4s labelled as GIFs in ZIPs and short silent MP4s explicitly chosen from Files. Treat names as hints only. Ignore ordinary archived videos. Convert selected clips on-device into looping GIFs for GIFs. Explain size or format failures and possible quality loss. Do not retain the original video.
6. A stock client should receive a standard image or animated attachment. Stock rendering controls background and bubble shape. No new wire type, native sticker metadata, pack installation, auto-saving on receipt or protocol changes. Measure real delivery and rendering separately from local composition.

## Follow-up acceptance

- Both Import controls offer WhatsApp and Files. WhatsApp shows a guide, opens WhatsApp on request and retains a saved-export fallback. The Share extension routes ZIP exports through local inspection and explicit Add confirmation before saving eligible media to the fork’s protected App Group. Archive intake never opens a recipient picker. The app reloads the library on return. Allow stopping conversion and saving. Skip links, aliases and hidden folder entries. Store no folder bookmarks. Files retains manual review. Both routes share validation and duplicate handling.
- Offer local notifications and an independent off switch in onboarding and notification settings. Keep production APNs disabled. Muting clears this installation’s pending and delivered notifications and badge while allowing synchronization. Include a local permission test and disclose background timing limits.
- Use a wired development install when the next tester visits. Keep any future registered-device exports private.

## Responsibilities and interface

| Component | Owns | Depends on |
|---|---|---|
| Local library | Validate, deduplicate, persist, list, delete and reset | ImageIO, CryptoKit, app-local storage |
| Gallery and send | Files selection, tabs, preview, removal and standard approval | Local library, Session attachment API |
| Batch intake | Bounded ZIP stream, selection, conversion and counts | Local library, ZIPFoundation, AVFoundation |

A transient candidate has a random handle, proposed tab, detected format, dimensions, frame count or duration, bounded preview and private source reference. Only accepted media becomes a saved item. Use a SHA-256 content identifier, canonical extension, tab and local media URL. Derive displayed metadata from validated bytes. Return added, duplicate or skipped with a safe reason. Never expose source paths to the sender. Pass an independent media copy or data with neutral filename and correct UTType into `PendingAttachment`, check expected encrypted size against `Network.maxFileSize`, then call `showAttachmentApprovalDialog`. The gallery never enqueues a message itself.

## Limits and privacy

- Use the iOS Files picker with scoped read access. No importer network calls, transcript parsing, source names in logs, chat identifiers, cloud sync or archive retention. Files providers may retrieve a chosen file. Recommend local storage. Use protected, backup-excluded application storage, clear temporary data on cancel, error and restart, and remove saved items on Session data reset.
- Proposed v1 bounds per operation are 250 MiB ZIP, 2,000 entries, 100 candidates, 100 MiB streamed output and 10 MB per candidate. Cap decoded work before full decode at 2,048 pixels per side, 180 frames and 40 million total frame pixels. Limit clips to 10 seconds, 480 pixels output long edge and 12 fps. Enforce actual byte counts, cancellation, CRC and Session's encrypted limit. Report exhausted budgets explicitly.
- Never extract by archive name. Reject absolute, parent, backslash and drive paths, links, encrypted entries, nested archives, malformed data and unsupported types. Ignore transcripts, audio and unrelated photos. Validate the actual media. Keep only approved media from the selection and clean partial writes. A failed batch must leave existing items intact.
- Use a unique app identifier, separate share and notification extension identifiers, shared fork-only App Group and keychain access, distinct display name and URL schemes. No stock data access. No production APNs. Keep signing settings personal and untracked. Never publish real exports, signing credentials, developer or device identifiers, live account data or tester details.

## Engineering and checks

Use Swift, UIKit and the existing Session scheme, deployment target iOS 15.6. Keep app code under `Session`, composer integration in `Session/Conversations`, Quick/Nimble tests under `SessionTests/Media`, and signing instructions in the fork documentation. Match surrounding Swift style, including typed locals such as `let pendingAttachment: PendingAttachment = PendingAttachment(...)` and descriptive `it("…")` examples. Use the build and test commands in [the plan](tasks/plan.md). Run synthetic format, privacy, error, lifecycle, archive and send-preparation tests plus real entry-point checks on both screen sizes.

Always review outgoing files, commits, build logs and tests before publication. Escalate any new dependency beyond the planned ZIP reader, destructive action, paid service or change to an unrelated account or repository. Keep distribution private to authorized devices. Record failures and unverified steps separately.

## Deferred and unknown

[WhatsApp Favorites](https://github.com/OliverOsmoSamuel/session-ios-stickers/issues/1) and [complete packs](https://github.com/OliverOsmoSamuel/session-ios-stickers/issues/2) are follow-ups. [Direct share import](https://github.com/OliverOsmoSamuel/session-ios-stickers/issues/3) requires a real WhatsApp handoff check. Actual export naming, stock rendering, provisioned devices, and live delivery require evidence. Use synthetic fixtures for automated checks. Do not infer compatibility from a successful build.

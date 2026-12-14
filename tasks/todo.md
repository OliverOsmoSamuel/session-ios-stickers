# Tasks and evidence

Each line names its dependency and verification. Check only after observing the result. Record external blockers separately.

- [x] 1. From 2.15.8, isolate app and extension IDs, group and keychain. Inspect all three products and entitlements for collisions and build both targets.
- [ ] 2. After 1, distinguish app and extension labels, links and background tasks. Verify the fork label, group fallback, URL schemes and startup alongside stock.
- [x] 3. After 2, save one validated WebP or PNG locally. Test invalid type, duplicates, protected persistence and restart with temporary storage.
- [ ] 4. After 3, add one button for the two accessible local tabs. Use Files to import and reopen one sticker offline, check each optional Giphy search stays in the chosen category.
- [ ] 5. After 4, open normal approval from the gallery. Test encrypted size rejection, cancel, correct media type and second send without losing the saved original.
- [ ] Checkpoint A. Run the actual composer entry on both sizes. Attempt local development signing and owner-device install after verifying isolation. Record launch and delivery independently.
- [ ] 6. After 5, support animated WebP and GIF, alpha, multi-file review and removal. Decode synthetic frame and alpha samples before and after preparation. Check no unexpected persistence.
- [ ] 7. After 6, clear the library on data reset and discard cancelled and stale staging. Test deletion safety with synthetic app data only.
- [x] 8. After 7, pin and credit ZIPFoundation. Build against the lockfile and check that archives are read with bounded callbacks, never extracted by path.
- [ ] 9. After 8, integrate ZIP review and counts. Exercise bad paths, links, malformed archives, CRC, invalid types, entries, byte limits, nested ZIPs, duplicates and transcripts.
- [ ] 10. After 9, convert selected short silent GIF-labelled clips and explicit local MP4s. Verify looping GIF output, rejection of ordinary ZIP videos, audio, long or oversized clips and cleanup.
- [ ] Checkpoint B. Repeat a mixed batch through Files on both sizes, check selection, cancellation, relaunch, offline behavior, removal and repeat sending.
- [ ] 11. After 10, document unofficial status, licensing, signing, limits and physical test procedure. Build both destinations and run regression tests. Verify live delivery only with authorized test endpoints.
- [ ] 12. After 11, configure Swift CodeQL, review the diff independently, address findings, inspect outgoing history and publish the fork-only PR. Verify checks and capture the final state.
- [ ] Checkpoint C. Report PR, checks, simulator tests, signing, installs, launches, sender and recipient observations individually. Leave unverified cases open.

## Evidence at implementation review

- The upstream test baseline passed locally. Xcode built the fork for arm64 iOS and compiled its simulator test bundles. Production push remains unavailable.
- Development signing and profile checks passed for the app and both extensions. Installation and a process launch succeeded on one iPhone 16 before the follow-up to wait for Files dismissal. No iPhone 12 installation or Ad Hoc distribution is claimed.
- The importer, library and core conversion logic passed a macOS harness with synthetic individual media and archives. Five candidates produced four distinct saved items after duplicate handling. Reopening and removal worked. Both animated images had 24 frames, and conversion produced a looping 15-frame GIF. Audio and overlong clips were rejected.
- The same harness rejected malformed archives and 2,001 entries. It skipped unsafe paths, a symlink, invalid content, a bad checksum, nested archives, oversize media, unrelated video and a transcript placeholder.
- Independent source review and a redacted scan of outgoing commits were performed. Follow [the PR](https://github.com/OliverOsmoSamuel/session-ios-stickers/pull/4) for revision-specific simulator and CodeQL results. The remaining unchecked items include live UI and interoperability checks.
- A later iPhone 16 simulator pass verified all 22 non-UI tests including Session attachment encryption and decryption, frame preservation, transparency, validation, deduplication, removal and conversion. The initial UI test found both tabs but failed to observe the Files presentation. The revised test waits for window attachment and checks the presenting gallery. Its result is tracked separately.
- The iPhone 12 simulator passed 20 of the initial 22 tests. The two tests subsequently corrected used an unreliable simulator video encoder and an unset image-dimension limit in the unit-test environment. A repeat is required on this size.
- The installed iPhone 16 update includes the Files dismissal change and an Icon Composer document with the unchanged upstream PNG and a larger sticker layer. Apple’s renderer produced default, dark, tinted and clear appearances. An installation does not establish a successful foreground launch.

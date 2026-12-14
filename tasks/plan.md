# Implementation plan · Session Stickers

Source spec: SPEC.md

## Single approval

After approval, commit the spec, plan and checklist together on `feature/local-stickers`. One lead owns integration, signing, the Xcode project and publication. Keep the first slice sequential. A worker may implement isolated import logic once the interface in the spec is agreed. Use an independent review of the changes. Avoid concurrent project edits. Implement in dependency order, write failing tests for behavior, make them pass, run regression tests and build, then record evidence and commit each verified task separately. Keep outstanding failures visible. Stop on unresolved decisions or actions outside the approved scope.

## Order and checkpoints

1. **Isolate the fork.** Use “Session Stickers” with an unofficial notice and a distinct app identity under `io.github.oliverosmosamuel.sessionstickers`. Give both extensions distinct suffixes. Replace shared group, keychain, URL and background identifiers consistently, including the App Group fallback. Remove production push and filtering entitlements, keep Background Modes and the App Group. Keep team selection local. Verify built products before any physical install.
2. **Prove one sticker.** Build the smallest protected library for one selected image, then the combined smile button and two-tab gallery with separate Giphy searches. Open a saved item through Session's existing approval. Check offline import, cancel, reopen, send preparation, relaunch and isolation on both simulator sizes. Attempt development signing and a side-by-side run on the connected test iPhone as soon as this works. No changes to stock Session.
3. **Complete media behavior.** Add animated and transparent fixtures, GIFs, multiple selection, deduplication, accessible item removal and reset cleanup. Check the bytes after normal Session preparation, including repeat sends. Fix any animation or transparency loss before claiming support.
4. **Review and import an export.** Add the pinned [ZIPFoundation 0.9.21](https://github.com/weichsel/ZIPFoundation/releases/tag/0.9.21) Swift package, revision `e7048f0569f0ba37df26f8357f560b9d25e9a284`, with license credit. Use streaming reads and controlled staging. Show candidates for individual confirmation in Files. The subsequent WhatsApp shortcut automatically saves matches in the chosen ZIPs or folder. Add selected silent MP4 conversion using AVFoundation and ImageIO. Exercise all limits, corrupt inputs and cleanup. Keep the app responsive and preserve existing media on failure.
5. **Verify and publish.** Exercise the actual composer and Files picker on both simulator models. Check both sending directions with authorized test endpoints where possible and separately record stock receipt, motion and transparency. Review the change independently. Inspect staged files, history since the released commit and private data, including commit metadata. Push only the feature branch to this fork. Open a PR to the fork's main. No merge or public binary release.
6. **Run native checks and hand off.** Use pinned GitHub Actions and CodeQL in Swift manual mode on standard `macos-26` arm64 with Xcode 26.6 and an unsigned simulator build. Verify installed compiler and analysis coverage, workflow outcome and billable runner class. Use minimal permissions, no signing secrets or paid runners. Only if coverage is unavailable, assess a free repo-only CodeRabbit setup without enabling trials or changing unrelated installations. Report what ran, test gaps, device steps and the best usable fallback.

The detailed acceptance and verification steps are in [todo.md](todo.md). The first checkpoint is a reusable sticker in the real composer. The second is a safe batch import. Final acceptance requires separate installation and message evidence.

## Reproduction

Run in the repository root with Xcode selected. Set DD to a dedicated DerivedData directory on a volume with sufficient space. The two named iOS 27 simulators were created for this project. Substitute an installed destination name on another Mac.

```sh
export DD="${DD:-$PWD/DerivedData}"
xcodebuild -resolvePackageDependencies -project Session.xcodeproj -scheme Session -derivedDataPath "$DD" -onlyUsePackageVersionsFromResolvedFile
xcodebuild build -project Session.xcodeproj -scheme Session -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" -disableAutomaticPackageResolution ARCHS=arm64 CODE_SIGNING_ALLOWED=NO
xcodebuild test -project Session.xcodeproj -scheme Session -configuration Debug -destination 'platform=iOS Simulator,name=Stickers iPhone 16' -derivedDataPath "$DD" -disableAutomaticPackageResolution -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1
xcodebuild test -project Session.xcodeproj -scheme Session -configuration Debug -destination 'platform=iOS Simulator,name=Stickers iPhone 12' -derivedDataPath "$DD" -disableAutomaticPackageResolution -parallel-testing-enabled NO -only-testing:SessionTests
xcodebuild build -project Session.xcodeproj -scheme Session -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath "$DD" -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO
git diff --check
```

## Risks and fallback

Keep build products and dependency checkouts on external storage. Xcode 27 compiled the unmodified simulator and arm64 device targets with signing disabled. Upstream project dependency warnings remain. Simulator testing uses disk on the internal drive, so run devices sequentially. Compare any regression failures to the unmodified tag. Device builds require a development team and profiles for three targets sharing a new group. Friends need registered devices and a matching distribution certificate and Ad Hoc profiles. No signing asset belongs in Git.

If provisioning blocks installation, deliver the tested simulator flow, unsigned device compile result and precise Xcode setup. If time limits batch work, preserve the working Files slice and list missing capabilities. If stock rendering fails, report the observed behavior without changing the protocol. Keep the user’s existing Session installation and data untouched.

## References

[Upstream build guidance](https://github.com/session-foundation/session-ios/blob/55ff78ff67d52fefe2751abec5e288d7f65e463d/BUILDING.md) · [Ad Hoc requirements](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile/) · [Swift CodeQL build modes](https://docs.github.com/en/code-security/reference/code-scanning/codeql/build-options-for-compiled-languages) · [Compiler support](https://codeql.github.com/docs/codeql-overview/supported-languages-and-frameworks/) · [Public runner billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)

## Guided import follow-up

1. Test the WhatsApp guide and saved-export fallback. Keep Files review available.
2. Route ZIP providers after screen unlock and before creating any message attachments. Read the temporary representation within its callback. Reuse bounded ZIP and image validation, then offer Add or Cancel.
3. Save only confirmed reactions in the existing fork App Group. Merge the gallery with existing local items, remove duplicates and honor deletion and reset.
4. Verify the provider, gallery and cancellation with synthetic exports, build both targets and install the development update. Verify the real WhatsApp handoff separately on a phone.

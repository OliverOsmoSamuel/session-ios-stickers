# Session Stickers · unofficial iOS build

This is an independent fork of [Session iOS 2.15.10](https://github.com/session-foundation/session-ios/releases/tag/2.15.10) by Session Technology Foundation. The upstream GPLv3 license and notices remain in place. This project is unaffiliated with Session and WhatsApp. Local alerts are available. Production push is unavailable, so background alerts can arrive late.

## First test

Use a disposable test account and Note to Self before trying a private chat. Stock Session and this app have separate identities and storage. The fork starts with its own onboarding. Keep recovery details private.

1. Save a small transparent WebP or PNG in Files. In a conversation that permits uploads, tap **+ → smile → Stickers → Import → Files**. The same smile button opens **GIFs**. Both tabs have Import.

   Saved media is available offline. To search online, choose **Search stickers on GIPHY** or **Search GIFs on GIPHY** in the corresponding tab. Session prompts for consent when Giphy is disabled. After consent the service receives searches. Cancel to return to your local library. Selecting an online result opens normal attachment approval without saving it to your local library.
2. Pick one sticker, inspect the preview and choose **Import**. Switch between **Stickers** and **GIFs**. Return after relaunch to check persistence. Touch and hold a saved item to remove it. Removing a library item leaves existing messages and the original file alone.
3. Tap a saved item. Check Session’s normal preview, the recipient and any draft or quote. Cancel once, then reopen and press **Send**. Check the same item can be sent again.
4. With a consenting test partner, repeat in each direction. Check static WebP, animated WebP, GIF and converted GIF on an unmodified client. Compare animation, transparency on light and dark backgrounds, size, replay and download after relaunch. Record sender and recipient observations separately.

## Import from WhatsApp

1. Tap **+ → smile → Import → WhatsApp**. Play **Watch walkthrough** for a 30-second offline demo or tap **Open WhatsApp**. You can also start directly in WhatsApp.
2. Open a chat and tap the name at the top. Scroll past **Groups in common**. Choose the green **Export chat** row just above **Clear chat**.
3. Choose **With selected media…**. For stickers only, turn off Photos, Videos, Audio and Documents. Leave **Stickers** on and tap **Export** at the top right. The ZIP can still contain chat text. For GIFs stored as clips, try including Videos. This can include private videos.
4. Swipe left on the app row below the suggested contacts and tap **More**. Scroll to the bottom of the Apps list and tap **Session Stickers** with the smile badge. If it already appears in the app row, tap it directly.
5. Check the counts, tap **Add**, then **Done** and return to the gallery. If asked to choose a recipient, cancel. Never use the normal document-send button for a chat archive. If screen lock is enabled, the extension requires the usual unlock.

For quicker access next time, use [Apple’s Share menu settings](https://support.apple.com/guide/iphone/customize-sharing-options-iphc572ca489/27/ios/27) inside WhatsApp. Choose **More → Edit**, tap **+** next to Session Stickers and drag it near the top of Favorites. Save the change. This customizes the menu for WhatsApp.

To bring individual WhatsApp Favorites over, send them to yourself in WhatsApp first, then export that chat.

The fork reserves recognized ZIP shares for local import, including ZIPs from Files. Share one export at a time. The extension inspects the temporary file while iOS provides it. It saves only confirmed reactions in the fork’s protected App Group and keeps existing in-app imports in place. The gallery combines both sources, hides identical copies, and removes both copies on deletion. Clip conversion or duplicates can reduce the final count.

### Saved exports

If the Share menu does not work, choose **Save to Files → On My iPhone** in WhatsApp. In the guide choose **Use a saved ZIP or folder**. This automatically saves eligible media across the whole selection, including subfolders and ZIPs in a folder. Select a dedicated export folder. The fork does not retain folder access. To review individual items, choose **Import → Files** instead.

[iOS protects other apps’ private storage](https://support.apple.com/en-ie/guide/security-pdf/sec15bfe098e/1/web/1). WhatsApp chooses which content to export. No permission gives this fork access to the entire WhatsApp library.

The export may include the transcript, private photos and other people’s messages. The importer does not read the transcript contents, upload the archive or keep a copy. Delete the original export from Files yourself when finished, including Recently Deleted if appropriate. A cloud-backed Files provider can download a file on request. Choose local storage for an offline test. Never attach real exports to an issue.

- WebP and static PNG go to Stickers. The GIFs tab collects original and converted GIFs. ZIPs and export folders only include PNGs whose names indicate stickers. Animated PNG is rejected because the standard PNG upload process would drop frames.
- For ZIPs and export folders, MP4 filenames must contain `-GIF-` to be considered. For a different naming convention, choose a clip directly in Files. Use a single silent video track of at most ten seconds. Conversion uses up to 480 pixels on the long side and 10 frames per second. Color and timing can change.
- Per import, allow up to 250 MiB of ZIPs, 2,000 archive entries, 2,000 folder entries, 100 candidates and 100 MiB of streamed media in the app. The Share extension allows 20 MiB of streamed media to limit memory use. Use the saved export option for larger batches. A single input is limited to 10 MB. Images are limited to 2,048 pixels per dimension, 180 frames and 40 million total frame pixels. Clips also have a source pixel budget. Session’s encrypted upload limit still applies. Split larger exports or choose individual files.
- Names and file paths from the archive are never used as destination paths. The gallery stores selected media in the application sandbox with file protection and backup exclusion. The gallery is local to this installation. It provides no separate vault or app-level encryption for the saved library. GIF and WebP files can retain embedded metadata. Only import and send media you are comfortable sharing.

## Notifications on this iPhone

Under **Settings → Notifications**, turn **Session Stickers notifications** on to allow local message alerts. Grant permission when iOS asks. Tap **Test local notification** to check the permission with a synthetic alert. If you previously denied it, allow alerts in iOS Settings. Turn the switch off to suppress the fork’s local alerts, sounds and badge. This clears the fork’s pending and delivered alerts and leaves stock Session, normal polling and conversation preferences alone.

Message alerts follow Session’s existing mute and mention rules. Check a message from another account in a different conversation. Note to Self is excluded. Turn on Background App Refresh in iOS Settings if available. [iOS schedules background refresh](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app). Refresh is not guaranteed, especially after force-quitting. [Upstream’s push limitation](https://github.com/session-foundation/session-ios/blob/55ff78ff67d52fefe2751abec5e288d7f65e463d/BUILDING.md#push-notifications) still applies. For reliable alerts when the same account is on both apps, keep stock notifications enabled and mute this fork.

### Can a developer account enable remote push?

An Apple Developer account can provision this fork for [Apple Push Notification service](https://developer.apple.com/documentation/usernotifications/troubleshooting-push-notifications). Session’s [push service configuration](https://github.com/session-foundation/session-push-notification-server/blob/v2/spns.ini.example) also requires a matching app topic and provider certificate. A separate service would need to handle encrypted Session notification subscriptions, protect subscription metadata and device tokens, and deliver to the correct APNs environment. It would require deliberate changes to routing, signing, registration and opt-out, followed by locked-device tests. Keep provider secrets on the server. This build uses local notifications only.

## Transport and differences from a native sticker

A saved item becomes an independent `PendingAttachment` with a neutral filename. The fork uses Session’s attachment approval, permission checks, pending upload and sending code. The recipient handles an ordinary media message. There is no new sticker message type, pack sync or guaranteed borderless presentation. Remote clients choose their own layout. Normal Session rules apply, including the [community upload exception](https://github.com/session-foundation/session-ios/blob/55ff78ff67d52fefe2751abec5e288d7f65e463d/SessionMessagingKit/Jobs/AttachmentUploadJob.swift#L331-L336). Never assume a community offers the privacy of a direct conversation.

## Building alongside stock Session

Read [BUILDING.md](BUILDING.md) for the original project and [the plan](tasks/plan.md) for simulator commands. Use the **Session** scheme and the locked Swift packages. The fork adds [ZIPFoundation 0.9.21](https://github.com/weichsel/ZIPFoundation/releases/tag/0.9.21) under MIT. Its notice ships in Settings. Local media UI strings are currently English.

1. Open `Session.xcodeproj`. Use **Signing & Capabilities** and automatic signing for **Session**, **SessionShareExtension** and **SessionNotificationServiceExtension**. Choose the same paid team locally. Never commit the team selection. For a different team, choose a globally unique reverse-DNS base and replace the fork prefix consistently.
2. For the configured team the base is `io.github.oliverosmosamuel.sessionstickers`. The extension suffixes are `.ShareExtension` and `.NotificationServiceExtension`. All three targets use `group.io.github.oliverosmosamuel.sessionstickers` and a shared keychain group consisting of the App Identifier Prefix and the base ID. The App Group must also match the fallback in `UserDefaultsType.swift`. Use literal App Group values because a build script reads them directly.
3. In the App Groups panel click **+** to create the group once, then choose the existing group for both extensions. Confirm all three profiles include it. If a profile lacks that entitlement, reselect the group in Xcode and refresh signing. Keep Background Modes. Do not enable production Push Notifications or notification filtering to bypass a provisioning error.
4. Connect and unlock the phone, trust the computer, enable Developer Mode, select the phone and press **Run**. Confirm the displayed app is **Session Stickers**. If prompted, allow development signing locally. Inspect signatures and all three embedded profiles before installation. Never install a build using stock IDs.
5. For friends, collect registrations privately, verify each device is registered on the same team and use a valid Apple Distribution certificate. Archive the **Session** scheme for generic iOS with the release configuration and choose **Distribute App → Release Testing** in Organizer for an Ad Hoc export using matching profiles for the app and extensions. Verify each tester is included. Distribute only to the intended registered devices with the matching source and notices. Keep certificates, profiles, tester lists and binaries out of Git and public issues. Testers with a Mac can install the privately shared export through [Device Hub or Apple Configurator](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices). Sending the IPA to Files alone does not install it. See [Apple’s Ad Hoc guide](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile/) and [App Groups guide](https://developer.apple.com/documentation/xcode/configuring-app-groups).

## Review status

Treat development signing, launching, importing, sending and receiving as distinct checks. Use the [fork PR](https://github.com/OliverOsmoSamuel/session-ios-stickers/pull/4) for current evidence. The [workflow](.github/workflows/local-media.yml) uses standard public macOS runners, no signing credentials and no uploaded builds. CodeQL only covers Swift compilation it observes. Passing scans cannot guarantee absence of defects.

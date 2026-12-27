# Apple attachments and nearby sharing

Verified on 2026-12-24 using Xcode 27.2, an arm64 Mac and synthetic data. The deployment targets are macOS 14 and iOS 17. These checks cover native parsing, authenticated local sessions and storage. They do not establish App Store approval or performance on a specific phone.

## Editing and receiving notes on the development branch

The notebook and referenced-note editors compare the entry that was opened with the current SQLite record while holding the writer lock. An edit or deletion from another window can invalidate a draft. A received replacement can do the same. The editor keeps a conflicting draft visible and lets you copy the text. Reopen the current entry to decide what to change. A deleted ID remains reserved. Automatic saving checks for identical note text in the same transaction as the insertion. You can still create a copy manually. A local correction advances the stored sync revision even if the sending device’s clock was slightly ahead.

Newly received chat messages carry an imported-history flag. They remain visible as history and cannot take the place of a locally typed instruction about how to use saved notes. An update to the star on an existing message keeps its local origin. Vey leaves earlier rows of uncertain origin unchanged.

## Reproduce the checks

From the project root, run the following on macOS with Xcode and Python 3 installed. All three commands use the app's [bridging header](../platforms/apple/VeyBridge.h), including the provider, agent, MCP, IM and storage headers. Each test links only the implementations it exercises.

```sh
tests/apple-files/run.sh
tests/apple-sync/run.sh
tests/apple-sync/run.sh --loopback
```

| Check | Observed result | Scope |
| --- | --- | --- |
| File import | 41 checks passed | Synthetic documents, malformed inputs, image and scanned-page OCR, cancellation, clipping and local HTML extraction |
| Pairing and data exchange | Passed | Two in-memory credential stores, two temporary SQLite databases, role and scope validation, cross-session isolation, signed invitations and authenticated frames |
| MCSession loopback | Passed | Two native sessions connected through in-process connection-data exchange, with no Bonjour advertisement |
| Foreground synchronization | Passed | New pairing, decline before content, explicit acceptance, initial import, a subsequent message, disconnect, trusted reconnect without a live grant, local rename, removal and a fresh confirmation challenge |

Four consecutive repetitions of the synthetic protocol and native loopback suites passed using new databases on each run. A 51-file Swift snapshot, including the app and UI SDK, passed source type-checking for macOS 14, iOS 17 device and iOS 17 simulator targets. These were compile checks against the installed SDK, with no new simulator created.

The sync tests use the actual C++ store, Apple models and transfer code. They substitute an isolated settings host and an in-memory credential store. No production Keychain entry or user conversation is opened. The loopback test does not exercise discovery over two physical radios. The local-network permission prompt, Bluetooth reachability, OS suspension during an active operation and real per-device Keychain entitlement behavior still require signed device testing. The file test deliberately feeds CoreGraphics an invalid PDF, which can emit a diagnostic even when the rejection passes.

## File import

[DocumentReader](../platforms/apple/Files/DocumentReader.swift) runs a serial worker off the UI actor and accesses only the file URL selected by the user. In **Knowledge → Read a file**, inspect the extracted text and save it to make the document available to enabled conversations. A normal image attachment in the composer follows the image request path instead. Import an image through Knowledge when the goal is local text recognition.

| Input | Treatment |
| --- | --- |
| PDF | Prefer embedded text. Run [Vision](https://developer.apple.com/documentation/vision/vnrecognizetextrequest) on blank or page-number-only text layers, respecting PDF copy permissions. |
| Images | Inspect dimensions, downsample with [ImageIO](https://developer.apple.com/documentation/imageio/cgimagesourcecreatethumbnailatindex(_:_:_:)) and OCR the first frame. |
| DOCX, XLSX, PPTX | Read selected ZIP members in memory. Follow workbook and presentation relationships, filter hidden sheets and rows, resolve shared strings, preserve cached values and expose unevaluated formula text only when needed. |
| ODT, ODS, ODP | Read supported paragraphs, headings and table text from `content.xml`. |
| Markdown, source files, CSV, TSV, HTML and RTF | Decode text locally. Delimited and plain text files can use heuristic GB18030, Big5, Shift-JIS or Japanese EUC recognition when UTF-8 fails. HTML is reduced to text with the C++ SDK. |

The [archive reader](../platforms/apple/Files/OfficeArchive.swift) verifies entry lengths and checksums and writes no members to the file system. [Office XML parsing](../platforms/apple/Files/OfficeReader.swift) rejects DTD declarations and external references to selected sheets or slides. It does not evaluate spreadsheet formulas, macros or scripts. The preview is a bounded text projection. Complex layouts, legacy binary Office files, password-protected archives, some hidden formatting and nonstandard encodings may be missing or rejected.

- Regular local inputs are limited to 32 MiB. The plain-text and HTML reader inspects up to 512 KiB. RTF is limited to 2 MiB. One preview holds at most 48 KiB of UTF-8. The marker `[…]` indicates clipping or an omitted section.
- A PDF can contribute up to 128 pages and eight OCR pages. Image decoding requests a thumbnail with a maximum long edge of 1,792 pixels. Image inputs above 80 million pixels or 32,768 pixels on either edge are rejected.
- A package has at most 8,192 members. Selected XML parts are limited to 8 MiB each and 24 MiB in aggregate. XML depth is limited to 128 levels and the parser accepts at most 350,000 start elements per part.
- Cancellation is checked between chunks, members and pages. A synchronous Vision request can finish before cancellation takes effect. A fresh temporary executable took about 31–33 seconds for first OCR on this Mac, with the system waiting on local model compilation. A repeat using a stable executable measured 348 ms for the image and 77 ms for the scan. Keep the reading indicator visible and avoid promising a fixed completion time.

## Nearby sharing

Open **Settings → Nearby devices** on both devices and enable sharing. Choose the other device, compare all eight digits on both screens, then confirm on both. A saved pairing can authenticate a later connection without repeating the code, provided both devices still remember each other. The sender chooses a text conversation, selected memory records or appearance preferences. The receiving device must approve the offered scopes before any selected content is released.

The [transport](../platforms/apple/Sync/NearbyRadio.swift) uses one foreground [Multipeer Connectivity](https://developer.apple.com/documentation/multipeerconnectivity) peer and requires an encrypted MCSession. The OS selects the available local path. No fixed Bluetooth route is promised. The app uses the Bonjour service `vey-nearby` with local-network usage descriptions, Bonjour declarations and macOS client/server sandbox entitlements. See Apple's [local-network guidance](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy). The SDK 27 headers deprecate MCSession in favor of [Network](https://developer.apple.com/documentation/network). Retain interoperability tests when migrating the transport.

1. The [pairing layer](../platforms/apple/Sync/NearbyPairing.swift) exchanges commitments and signed, fresh Curve25519 agreement keys. [CryptoKit](https://developer.apple.com/documentation/cryptokit/curve25519) derives independent keys and the comparison code from the ordered transcript. New or one-sided pairings require explicit confirmation on both screens.
2. [Keychain storage](../platforms/apple/Sync/NearbyTrust.swift) uses the app's device-only, non-synchronizable Vault for its signing identity and trusted public keys. Up to 32 local records retain names, last contact and transfer counts. A nickname is local. Forgetting a device ends sharing and removes its pin. Copies already imported remain on disk.
3. The [channel](../platforms/apple/Sync/NearbyCrypto.swift) uses [AES-GCM](https://developer.apple.com/documentation/cryptokit/aes/gcm), per-direction counters and a session binding. Encrypted frames are at most 32 KiB. The maximum reassembled payload is 1.5 MiB. Replayed, reflected, out-of-order, oversized and damaged frames are rejected. This is functional verification of a custom application protocol. An independent security audit has not been performed.
4. [Transfer records](../platforms/apple/Sync/NearbyData.swift) are explicitly typed. An offer identifies opaque record IDs, counts and available scopes. The recipient can accept a subset, merge records by ID or import a copy with new IDs. The store compares timestamps and deterministic tie-breakers. Conflicting message identity, existing private content and deleted destination chats prevent unsafe merges.
5. New memory records arrive disabled. A changed note must be re-enabled before recall. Appearance transfer covers the theme, Enter-to-send, suggestion visibility and reasoning level. Provider URLs, API keys, proxies, tools, service credentials, permissions, custom instructions, schedules, private conversations, attachments, incomplete messages and raw diagnostics have no transfer field. A screen for likely credentials can reject text, but arbitrary prose can still contain secrets. Review text before sharing.
6. Live updates require separate consent for one conversation and direction. The sender coalesces local writes for 500 ms and sends changed message records after the preceding receipt. The recipient can stop at any time. Disconnecting or moving the app to the background ends the grant. Reconnecting restores device trust only. Deletions do not propagate. Real-time replication is limited to Apple foreground sessions, with no cloud relay, public proxy listener or cross-platform transport.

A single transfer can contain up to 500 text messages and 64 saved memories. A message can contain at most 128 KiB and a note at most 16 KiB. A live grant cannot include notes or preferences. The database merge is transactional. Appearance settings use a separate settings file and are saved after the database step. A settings-write failure can therefore leave imported text records in place. Inspect local copies before retrying an interrupted transfer.

### Reproduce an incoming connection on macOS

Use two devices with Vey in the foreground on the same local network. No model account is needed. On a Mac, open **Vey → Settings** with Command-comma, then find **Nearby devices** in the Workspace section. Turn on **Nearby sharing** and note the name next to **This device**. Follow the same steps on the other device. For this test, choose the first Mac from **Available devices** on the second device.

The first Mac receives the invitation and displays **Connection request**. Decline it to stop there without sharing content. To continue on a first pairing, choose **Compare codes**, check both screens and confirm only if the codes agree. A data transfer needs its own selection and acceptance. Switch off **Nearby sharing** to stop advertising and disconnect.

The Mac sandbox declares [incoming network connections](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.network.server) for this receiving role. [MCNearbyServiceAdvertiser](https://developer.apple.com/documentation/multipeerconnectivity/mcnearbyserviceadvertiser) advertises the `vey-nearby` service and delivers invitations. The outgoing client entitlement covers the initiating role and connections to configured services. The app includes the local network purpose string and Bonjour declarations. A suite using a loopback session alone cannot verify a local network permission prompt or peer discovery.


## Device acceptance checklist

Use two test installations with synthetic content. Deny then re-enable Local Network access and verify discovery recovers. Confirm a matching code, reject a mismatched code, and verify a remembered device can reconnect. Decline a transfer and inspect the receiver for zero new rows. Repeat with a text chat, a disabled imported memory and an appearance change. Verify the original service selections and credentials remain local. Interrupt live sharing by locking or backgrounding the sender, then reconnect and confirm no further messages arrive without renewed approval. Test one mixed-language scan and one large workbook on the lowest-memory supported device. Record cold and warm latency separately.

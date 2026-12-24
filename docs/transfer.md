# Move a copy between devices

Local-only conversations and their branches are excluded from this transfer profile starting in 1.3. A recipient running an older version cannot enforce that restriction. Explicit copying and ordinary file exports can still disclose conversation text.

Use **Settings → Encrypted transfer** on Apple devices or **Settings → Transfer between devices** on Android and Windows. This is a one-time file exchange. You can carry the file on removable media or use an operating-system file transfer over a local network or Bluetooth where supported. Vey does not require a public relay or a Vey account. The file location or external sharing service you choose can have its own sync or retention policy.

## On the sending device

1. Choose a completed conversation, individual enabled notes, appearance settings or a combination. Android and Windows export from the current chat. Apple lets you choose a saved chat. Private chats, raw tool records, hidden provider state, endpoint settings, instructions and attached files are excluded.
2. Read the preview. Common key patterns are screened as a precaution, but arbitrary sensitive text cannot be recognized reliably. Remove sensitive details from the selected material before proceeding.
3. Save the encrypted file, usually named `Vey.veytransfer`. Preserve the separate 43-character key while it is available. Deliver that key through a different trusted channel. Anyone holding both items can read the transfer. Without the key, Vey cannot restore the exported file. You can start a new export with a fresh key while the original data remains available.

## On the receiving device

Open the transfer screen and choose the file. On supported Apple systems you can also open this file directly in Vey. Enter the separate key and unlock the preview. Check individual items before confirming. No chat or note is written on the preview step. Import creates new local records. Importing the same selection twice therefore creates two copies. Existing chats and model credentials stay unchanged.

- Imported memories start disabled. Inspect them and activate only what future requests should use. Older clients without the disabled-note field may not respect it. Review or remove imported notes before downgrading.
- Appearance only changes the light or dark preference, glass preference and text size. It does not change the app icon. A device without launcher support retains the primary icon.
- The file carries at most one chat, 500 text messages and 64 notes. Encoded plaintext must fit in 1 MiB. Windows and Android retain at most 512 saved notes in total. Transfer fewer items if the preview rejects a selection.
- The Apple host writes new chat and note records together in SQLite. Appearance is a separate local preference. Windows and Android restore previously written records if a detected failure interrupts a multi-record import. An abrupt process exit or power failure can leave partial changes. Keep the source until you have checked the imported copy.
- Clipboard history and third-party clipboard managers are outside Vey's control. Treat a copied key as sensitive. The transfer key differs from API credentials and app installation credentials.

For ongoing sharing between Apple devices, see [verified pairing and live changes](apple-integration.md). File transfer does not grant an ongoing device permission.

## Interoperability

The [versioned profile](transfer-format.md) uses [JWE Compact Serialization](https://www.rfc-editor.org/rfc/rfc7516#section-3.1) and [A256GCM](https://www.rfc-editor.org/rfc/rfc7518#section-5.3) with an independent random key per file. [Apple CryptoKit](https://developer.apple.com/documentation/cryptokit/aes/gcm) and [Web Crypto](https://developer.mozilla.org/en-US/docs/Web/API/SubtleCrypto/encrypt) provide authenticated encryption. No service request occurs during the migration.

Run `sh platforms/shared/tests/transfer.sh` for synthetic format, storage and UI tests. On a Mac, run `tests/apple-transfer/run.sh` for the Apple file and storage checks and the cross-platform interchange. The test bridge passes synthetic data only through process pipes. It does not accept command-line keys or save them to disk.

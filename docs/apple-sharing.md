# Receive shared content on Apple devices

Vey can review a selection, web link, supported document or still image before adding it to the local composer. The preview shows the destination conversation and current mode. The import path cannot start a model request. **Add to draft** edits the composer. Sending is a separate user action.

## Entry points

| Source | User action | Result |
| --- | --- | --- |
| Files on iPhone or iPad, Finder on Mac | Choose Vey in **Open With** for an advertised file type. | A read-only preview opens after the current UI is free. |
| Shortcuts on iPhone, iPad or Mac | Supply text to **Draft a message**, a URL to **Review a shared link** or a file to **Review a shared file**. | The app runs in the foreground and queues the item for review. |
| macOS Services | Select text in another app and choose **Services → Review Selection in Vey**. | The service reads one item from the invocation's pasteboard. It never changes the general clipboard. |
| Drag and drop | Drag a single text selection or HTTP(S) link into Vey. | A local preview opens. Links are kept as text and never fetched. |

### Enable a shortcut in the iPhone or iPad share sheet

1. In Shortcuts, make a new shortcut and open its details. Turn on **Show in Share Sheet**.
2. Select one input family and add the matching Vey action from the table. Set its parameter to **Shortcut Input**. For a web page, choose a URL as the input to the link action.
3. Name the shortcut, then invoke it from an app's Share menu. Make separate shortcuts for files and selections if needed.
4. Review the destination and payload. Edit the text or choose how to handle an existing attachment. A document can also be appended as text.

Apple controls which destinations appear for each item. A user-created shortcut must be enabled once to appear in the share sheet. Registering document types does not guarantee an app icon in every third-party share sheet. On Mac, the system may require the user to enable the service in Keyboard settings. Vey does not change these settings. See [Apple's share-sheet setup](https://support.apple.com/guide/shortcuts/launch-a-shortcut-from-another-app-apd163eb9f95/ios) and [supported shortcut input types](https://support.apple.com/guide/shortcuts/input-types-apd7644168e1/ios).

## Local state and privacy

* The existing draft is preserved. New text is appended with a line break. A new attachment requires explicit replacement when another file is present. An active request or permission sheet defers review. An invalidated draft, conversation, file selection or mode prevents a stale confirmation.
* Pending data stays in app memory. At most four items and 16 MiB of prepared content wait at once. A dropped selection is limited to 128 KiB of UTF-8 text. The complete composer remains subject to its 200,000-byte budget.
* The application opens a user-selected file read-only and coordinates the read with its file provider. It rejects directories, aliases, symbolic links, private application storage and files above 32 MiB. Download a cloud placeholder before importing it. System file providers may perform their own delivery when the user selects a file.
* The document reader extracts at most 48 KiB of text from plain text, Markdown, CSV, TSV, JSON, PDF, modern Office and OpenDocument files. Only the projected text becomes a document attachment. Scans depend on local OCR support. Check the preview for omissions.
* JPEG, PNG, HEIC, HEIF, WebP, TIFF, GIF and AVIF files produce a single still image. The application rebuilds the image without the original location metadata. The image decoder on the device determines format support.
* Device-transfer packages belong to the dedicated migration flow in Settings. The ordinary document declarations omit that type and the draft adapters refuse the extension, including mixed case and a misleading supplied filename.
* The shortcut bridge no longer writes message text into preferences. A previously queued app-local draft is migrated into the review queue. The existing widget URL contract remains unchanged. Never embed a message, credential or file path in a custom URL scheme.

## Deployment

The app targets iOS/iPadOS 17 and macOS 14 or later. The registration uses the host's [document types](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundledocumenttypes), [alternate handler rank](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundledocumenttypes/lshandlerrank), foreground [App Intents](https://developer.apple.com/documentation/appintents/configuring-the-runtime-behavior-of-your-app-intents) and [macOS Services](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/SysServices/Articles/providing.html). It introduces no additional bundle ID, URL scheme, signing entitlement, App Group, exposed Documents directory or background process.

A dedicated Share extension is a different deployment option. The extension and host run in separate sandboxes. A durable handoff through a shared container would require [App Group registration and provisioning](https://developer.apple.com/documentation/xcode/configuring-app-groups) for the intended host and extension. The public and internal products should keep separate containers. The current design uses an explicit foreground action and an in-process review queue.

## Validation

Run `tests/apple-share/run.sh` on macOS with Xcode and Python 3. The tests use an isolated host, an in-memory item provider and synthetic files. They cover file and link imports, intent execution, queue ownership, cancellation, editing, stale destinations, size limits, transfer-package exclusion and retention of an existing attachment. The intake tests never request a real clipboard, permission, network service or user file.

After an authorized installation, verify the system's own discovery behavior separately. Exercise cold and warm launch, each device locale, user-selected Files documents, a disabled shortcut, a live conversation in progress, an existing draft and an existing attachment. Confirm that cancellation leaves the composer unchanged and that an explicit send still follows the normal disclosure process.

# Documents and interactive outputs on the device

For current behavior, see [attachment preview and selection](attachments.md) and [local reply tables](reply-appearance.md#work-with-a-reply-table). The study below describes the earlier design and remaining opportunities.

**Feasibility study for Vey 1.3.1 · 24 December 2026**

Start with one complete task. Open a local workbook, select the visible rows, check a total, correct a label, then save a new workbook and a one-page PDF. Each step should work in airplane mode with no model configured. The same selection could drive a chart, an interactive filter or a short animation. This path would deliver useful results even on phones that cannot run a coding environment.

This study reviews public source and platform documentation. The proposals and performance targets below have yet to be tested on devices.

## What works today

| Host | Public implementation | Current boundary |
| --- | --- | --- |
| iPhone and iPad from 17, Mac from 14 | `platforms/apple/Files/` reads text, HTML, CSV, RTF, PDF, images, DOCX, XLSX, PPTX, ODT, ODS and ODP. The Library can save and edit extracted text. | The reader accepts up to 32 MiB and returns up to 48 KiB of UTF-8. Text input reads at most 512 KiB. PDF processing considers up to 128 pages and attempts OCR on up to eight. Extraction loses layout and cannot reconstruct an Office file. |
| Apple Canvas | `platforms/apple/UI/CanvasPage.swift` opens message text or the first HTML block, edits source, previews it in a nonpersistent WebKit view and exports HTML. JavaScript is off by default. | The session holds one draft. The export writes the source alone. Opening it elsewhere removes the preview's restrictions. |
| Windows 10 version 2004 or later with WebView2, Android 8 or later with a current WebView | `platforms/shared/ui/app.js` and the native hosts accept a selected UTF-8 attachment up to 256 KiB, offer a single JPEG or PNG input and export Markdown. | The packaged interface can communicate with native code. Keep generated pages out of that view. These hosts currently lack the Apple document reader and Canvas. |

The shared tools SDK in `vendor/mcp-tools-sdk/src/tools.cpp` already returns passage offsets from `document_find`. Apple can restrict searches to selected Library documents. The app includes no general shell or bundled model. Local parsing and model processing are separate decisions. A hosted model receives what the user sends. A loopback address alone cannot establish where a model service processes data.

Useful reference points are [ChatGPT’s editable blocks and stoppable Python runs](https://help.openai.com/en/articles/20001246-working-with-writing-blocks-and-code-blocks-in-chatgpt), [Claude’s Office outputs](https://support.claude.com/en/articles/12111783-create-and-edit-files-with-claude) and [animation exports](https://support.claude.com/en/articles/17153992-what-are-artifacts-and-how-do-i-use-them), and [Gemini’s editable previews](https://support.google.com/gemini/answer/16047321?hl=en). These describe user workflows. They provide no evidence of offline operation in Vey.

## Read once and keep the source location

1. **Open a copy.** Use [Apple security-scoped access](https://developer.apple.com/documentation/foundation/nsurl/startaccessingsecurityscopedresource%28%29), [Android document intents](https://developer.android.com/guide/components/intents-common.html?hl=en) or a [Windows file dialog](https://learn.microsoft.com/en-us/windows/win32/shell/common-file-dialog). Read only the chosen handle. Check the actual type and count bytes while reading. Release access promptly. A picker can represent a cloud provider. For offline work, require a locally available file and destination. Explain when availability cannot be verified.
2. **Show coverage.** Keep page numbers and text rectangles, section paths, slide identifiers, sheet names and cell ranges alongside excerpts. Mark OCR, omitted regions, uncertain readings and cached formula results separately. Let the user select another range when a limit is reached. Keep the 48 KiB preview separate from the full working copy.
3. **Review the selection.** Tap a citation to jump back to the source. Treat document content as data. Never let a cell, comment or page authorize a tool call. Only expose supported operations in the existing SDK catalog. Give the model opaque document and revision IDs, selected ranges and bounded results. Keep paths, credentials and unrelated documents private. Require a separate deliberate action before sending any excerpt to an online provider.

### Platform choices

| Host | Proposed local reader | Constraint and fallback |
| --- | --- | --- |
| Apple | Retain [PDFKit](https://developer.apple.com/documentation/pdfkit/pdfdocument) and [Vision](https://developer.apple.com/documentation/vision/vnrecognizetextrequest). Extract embedded text first. | Preserve copy restrictions. Offer progress and page selection. Vey’s existing OCR record in `docs/verification.md` reports one Mac cold start around 36 seconds and omitted Chinese and Japanese controls on forced fallback. Never silently substitute guessed digits. |
| Android | Render one page at a time in an [isolated process](https://developer.android.com/reference/android/graphics/pdf/PdfRenderer). Use [getTextContents](https://developer.android.com/reference/android/graphics/pdf/PdfRenderer.Page) where available from API 35. | Older devices need another text decoder or OCR. If recognition is unavailable, offer page images with a clear explanation. |
| Windows | Use [Windows.Data.Pdf](https://learn.microsoft.com/en-us/uwp/api/windows.data.pdf.pdfpage.rendertostreamasync) for rendering and installed [Windows.Media.Ocr](https://learn.microsoft.com/en-us/uwp/api/windows.media.ocr) languages in MSIX builds. | The OCR API requires package identity. The portable build needs its own reader or a visual preview. |

For offline OCR on portable Windows and older Android, evaluate [Tesseract](https://github.com/tesseract-ocr/tesseract) with selected [fast language data](https://github.com/tesseract-ocr/tessdata_fast), both Apache 2.0, and [Leptonica](https://github.com/DanBloomberg/leptonica/blob/master/leptonica-license.txt), BSD two-clause. Preinstall only the chosen languages. Measure startup, memory and recognition of amounts. [Bundled ML Kit](https://developers.google.com/ml-kit/vision/text-recognition/v2/android) adds about 4 MB per script per architecture. Its [terms describe metrics and update traffic](https://developers.google.com/ml-kit/terms), which rules it out for a strict zero-network path.

## Edit a copy and deliver a usable file

**First milestone.** Provide selection, comments, before-and-after review, undo and **Save a copy** for text, Markdown and tables. Preserve delimiters, quoting, encodings and leading zeros. Give users explicit choices for [spreadsheet formula risks in CSV](https://owasp.org/www-community/attacks/CSV_Injection). Prefer typed XLSX text cells for untrusted strings. Restrict calculations to explicit operations such as sum, filter, group and sort. Display the selected range and the handling of blanks.

| Output | Implementation choice | Boundary |
| --- | --- | --- |
| New XLSX | [libxlsxwriter](https://libxlsxwriter.github.io/), [FreeBSD license and dependency notices](https://github.com/jmcnamara/libxlsxwriter/blob/main/License.txt). Use [sequential rows](https://libxlsxwriter.github.io/working_with_memory.html) and private temporary storage. | [Creation only](https://libxlsxwriter.github.io/faq.html). Provide verified values or mark results pending recalculation. |
| New DOCX or PPTX | Fill a small set of bundled [Office Open XML](https://ecma-international.org/publications-and-standards/standards/ecma-376/) templates. Use [miniz](https://github.com/richgel999/miniz) for ZIP and [Expat](https://github.com/libexpat/libexpat/blob/master/expat/COPYING) for streaming XML. Both use MIT terms. | Begin with paragraphs, headings, tables and images. Keep [OpenDocument](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part2-packages/OpenDocument-v1.3-os-part2-packages.html) import-only until independent round-trip tests pass. |
| New PDF | Draw reviewed content with [Core Graphics](https://developer.apple.com/documentation/coregraphics/cgcontext/init%28_%3Amediabox%3A_%3A%29), [Android PdfDocument](https://developer.android.com/reference/android/graphics/pdf/PdfDocument) or [WebView2 PDF printing](https://learn.microsoft.com/en-us/microsoft-edge/webview2/how-to/print) of an app-owned template. | Preview pagination and missing glyphs. Offer a separate annotations file for imported PDFs. Covering text visually cannot guarantee redaction. |

**Later editing.** Allow a narrowly scoped change to a supported paragraph or cell only after checking the revision and previewing the diff. Preserve unrelated parts, relationships, styles and formulas. Detect signatures, macros, hidden data, external links and unsupported objects before offering a copy. Fall back to a clean new document when preservation or privacy is uncertain. Never regenerate an original from the clipped preview.

Carry over the Apple reader’s 8 MiB per selected ZIP entry and 24 MiB total decompression limits. Reject ambiguous names, traversal, links, recursive archives, DTDs and external entities. Keep transfer files outside general import. Stage privately, validate and reopen before export. Use an atomic rename where available. Report incomplete provider writes, clean temporary files on cancellation or recovery, and exclude working copies from backup and transfer by default.

## Interactive pages and code

**Preview first.** Add a result card with **Source**, **Preview**, **Versions** and **Export**. Store a manifest of relative file names, media types, sizes and revisions with the chat. Make edits reversible and restore the last good version after a restart. Temporary chats should discard drafts on exit unless explicitly exported. Offer a static PDF or PNG, a self-contained page and a reviewed ZIP for multi-file work. Warn when exported HTML contains active code.

Start with app-owned controls for charts, sliders and filters driven by validated data. For custom HTML, use a separate disposable view with scripts off by default, an [opaque sandboxed frame](https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/iframe), a restrictive content policy and host-level denials for requests and navigation. Remove native messaging, shared storage, file access, downloads, permission prompts and popups. Review the [Android bridge guidance](https://developer.android.com/privacy-and-security/risks/insecure-webview-native-bridges) and [WebView2 settings](https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/security). When isolation cannot be verified, show source or an inert rendering. Avoid package downloads and external fonts.

**Execution is a separate decision.** Keep **Run** unavailable unless the user can inspect the exact source, control the input, stop the run and rely on enforceable resource limits. A model may propose code. Only a user can authorize execution. Keep the default tools limited to deterministic transformations.

| Host | Candidate for a later evaluation |
| --- | --- |
| iPhone and iPad | Keep general execution unavailable. Review [Apple guidelines 2.5.2 and 4.7](https://developer.apple.com/app-store/review/guidelines/) before broadening the preview. Bundling an interpreter alone cannot establish eligibility. |
| Android | Check [AndroidX JavaScriptSandbox](https://developer.android.com/reference/androidx/javascriptengine/JavaScriptSandbox) support, maximum heap and termination features at runtime. Review its [Apache 2.0 notice](https://android.googlesource.com/platform/frameworks/support/%2B/99aadc7cc6ecbaae0abff8bf0de1f6d482bc86b7/javascriptengine/javascriptengine/src/main/java/androidx/javascriptengine/JavaScriptSandbox.java) and [Google Play policy](https://support.google.com/googleplay/android-developer/answer/16559646) before distribution. |
| Mac and Windows | Evaluate a separate [sandboxed](https://developer.apple.com/documentation/security/app-sandbox) [XPC service](https://developer.apple.com/documentation/xpc) on Mac or [AppContainer](https://learn.microsoft.com/en-us/windows/win32/secauthz/appcontainer-isolation) with [job limits](https://learn.microsoft.com/en-us/windows/win32/procthread/job-objects) on Windows. [QuickJS](https://bellard.org/quickjs/quickjs.html), MIT, offers memory and interrupt controls. It still needs process isolation. |

Start a new worker for each run. Bound input and output. Deny network, shell, credentials and ambient file access. Discard the worker on stop or failure. Defer [Pyodide](https://pyodide.org/en/stable/usage/downloading-and-deploying.html) until the team measures runtime size and tests process isolation. Review its [MPL 2.0 terms](https://github.com/pyodide/pyodide/blob/main/LICENSE) and each included Python package separately.

## Animation and mobile budgets

Use one editable timeline for shapes, text, transforms and keyframes. Provide scrubbing, pause, replay, reduced motion and a poster frame. Export the source, a standalone HTML animation or a silent MP4 if the device supports encoding. Evaluate [ThorVG](https://github.com/thorvg/thorvg), MIT, for a restricted SVG or Lottie subset. Avoid external assets and expressions. Encode frames incrementally with [AVAssetWriter](https://developer.apple.com/documentation/avfoundation/avassetwriter), [MediaCodec](https://developer.android.com/reference/android/media/MediaCodec) and [MediaMuxer](https://developer.android.com/reference/android/media/MediaMuxer), or [Media Foundation](https://learn.microsoft.com/en-us/windows/win32/medfound/tutorial--using-the-sink-writer-to-encode-video). Offer PNG frames when encoding fails.

Begin trials at 1280 × 720, 24 fps and ten seconds. Two RGBA frames need about 7 MiB before renderer and encoder overhead. Retaining all 240 would take about 844 MiB. Serialize OCR and video export on phones. Lower the resolution under pressure and pause when backgrounded.

The proposed open-source libraries carry no per-document service charge. Budget for app size, system codec availability, memory, language packs, maintenance and license notices for each pinned build. No paid API is required for these workflows.

## Acceptance checks before release

Use synthetic English, Chinese and Japanese fixtures on each host. Record OS, hardware, runtime, build, cold and warm latency, peak memory, temporary bytes, app size change and failure count.

- **Privacy.** Complete import, edit, preview, reopen and export without a model in airplane mode. Repeat with connectivity and observe zero outbound requests from the workflow. Cancel at each stage. Verify original bytes and cleanup after restart.
- **Fidelity.** Compare mixed scans, rotated pages, hidden sheets, quoted CSV and formula cells against known answers. Verify every citation and omission. Open outputs in independent readers and check pagination, glyphs, cell types, saved values and untouched parts.
- **Control.** Test missing runtimes, unsupported languages, denied permissions and resource exhaustion. Require an immediate visible Stop response and worker termination within one second for any enabled code runner. Confirm that a failed preview leaves chat usable.
- **Delivery.** Reopen a multi-file result offline after a restart. Verify first, middle and last frames, dimensions and duration to within one frame. Check reduced motion, screen-reader labels and deletion of all associated drafts.

# Apple attachment tests

Run `tests/apple-files/run.sh` on macOS with Xcode and Python 3. The script creates a temporary directory, generates synthetic files, links the real C++ HTML extractor, then compiles the Apple reader and a minimal test host. No account, model service or real document is needed.

The fixtures cover Unicode, selected GB18030, Big5 and Shift-JIS delimited exports, PDF text, raster-only PDF pages, image OCR, RTF, HTML, DOCX, XLSX, PPTX and OpenDocument text. Negative cases cover cancellation, malformed archives, unexpected encryption, unsupported paths, invalid shared string indexes, external workbook targets and XML declarations. The deliberately malformed PDF can trigger a CoreGraphics diagnostic.

## Scope and limits

- A single actor serializes document work. Inputs must be regular local files up to 32 MiB. Plain text and HTML inspect the first 512 KiB. RTF input is limited to 2 MiB. Text previews are at most 48 KiB of UTF-8, including an omission marker when clipped.
- PDF parsing checks the first 128 pages and performs local Vision OCR on up to eight pages without useful text. Images are downsampled to a 1,792-pixel long edge. Only the first image in a sequence is used. Recognition accuracy, ordering and first-use latency depend on the device.
- The in-memory archive reader supports stored or deflated members with verified checksums. Selected XML parts are limited to 8 MiB each and 24 MiB combined. DTDs, ZIP64, encrypted entries and split archives are unsupported. XML parsing rejects external entities and limits nesting and node count.
- Spreadsheet previews preserve visible cached values and provide formula text where no cached value is present. The reader does not calculate formulas, import embedded objects, fetch external links or reconstruct an Office layout. Some hidden formatting and unsupported Office elements may not survive conversion. Legacy text encoding detection is heuristic. Review the preview before sharing it.

The data flow follows Apple's [PDFKit](https://developer.apple.com/documentation/pdfkit/pdfpage), [Vision](https://developer.apple.com/documentation/vision/vnrecognizetextrequest) and [ImageIO](https://developer.apple.com/documentation/imageio/cgimagesourcecreatethumbnailatindex(_:_:_:)) APIs. The ZIP field layout is described by [PKWARE](https://pkware.cachefly.net/webdocs/casestudies/APPNOTE.TXT). Office part ordering follows the [Workbook](https://learn.microsoft.com/en-us/office/open-xml/spreadsheet/structure-of-a-spreadsheetml-document) and [Presentation](https://learn.microsoft.com/en-us/office/open-xml/presentation/structure-of-a-presentationml-document) relationships.

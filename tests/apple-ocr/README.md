# Local OCR recovery

Run `tests/apple-ocr/run.sh` on macOS with Xcode and Python 3. Use `tests/apple-ocr/run.sh --fallback-only` for the bounded recovery checks without an accurate Vision pass. Run `tests/apple-files/run.sh` as a separate regression suite.

The tests draw a synthetic text line in memory and exercise four physical orientations. They also create raster-only PDF pages with nonzero crop origins and the corresponding PDF rotation metadata. An upright-only reading verifies that the existing PDF transform is correct, independently of the fallback. The full suite additionally exercises JPEG orientation metadata and the production image and PDF entry points. It uses no screenshots, cameras, network services or user documents.

## Behavior

Embedded PDF text remains the first choice. The ordinary OCR path still uses [Vision's accurate text recognition](https://developer.apple.com/documentation/vision/vnrecognizetextrequest), automatic language detection and supported language preferences. Existing page, pixel and output limits are unchanged.

When the accurate pass throws a non-cancellation error or returns no text, a local fast pass tries the original orientation followed by the three other right angles. A candidate is accepted only when the same orientation produces matching text at the input resolution and 80% scale, ignoring Unicode normalization and whitespace differences. A mismatch, replacement character or missing second reading cannot authorize a result. The first successful candidate ends the search. Fast results use the existing omission marker `[…]` because recognition may be partial. No content is uploaded to recover from a local recognition failure.

This check reduces transcription errors without proving correctness. The [languages available to the fast engine](https://developer.apple.com/documentation/vision/vnrecognizetextrequest/supportedrecognitionlanguages()) can be fewer than those supported by the accurate engine. A scan may be omitted or fail when the device cannot recognize its script. Keep the original available, especially for numbers and multilingual text. Cold model loading can still delay the first accurate request.

The recovery suite also injects inconsistent digits, replacement characters, cancellation and a successful mixed-language primary answer. It verifies that cancellation stops immediately and a successful multilingual answer is returned unchanged.

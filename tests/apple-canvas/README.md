# Recognizing complete HTML in Apple chat

In an ordinary completed assistant reply Vey can offer **Open in Canvas** for an HTML document or a marked HTML fragment. A reply with several distinct sources gets a menu. The reader keeps the original chat message. The composer also has a dedicated Canvas mode.

This is a conservative text recognizer. It accepts a full HTML document at the start of a line after prose, a complete HTML or HTM fence including uppercase and tilde forms, and an unlabelled fence containing a full document. It can miss valid HTML that relies on implicit closing tags, uses unsupported quoting or starts on the same line as surrounding prose. It never opens a web view, reads the network or executes text while scanning. The Canvas editor starts on the source tab with JavaScript off. The user must deliberately enable scripts inside the existing isolated preview.

The inline control applies only to completed assistant rows. The scan uses a 1 MiB UTF-8 limit, up to 64 candidates, 12 distinct accepted sources and a maximum nesting depth of 128. The message stays available when no candidate is found. The scanner is independent of the preview's WebKit access policy.

Run these commands from the repository root on macOS with Xcode. The optional timing mode processes large synthetic text. No account, model or simulator is needed.

```sh
bash tests/apple-canvas/run.sh
bash tests/apple-canvas/run.sh --measure
```

The checks use the parser extracted from the production Swift source. They include mixed prose, multilingual content, malformed markup, duplicate blocks, raw text regions, embedded backticks, incomplete fences and size limits. The [loopback UI scenario](../apple-ui/README.md) separately exercises entry from the ordinary composer.

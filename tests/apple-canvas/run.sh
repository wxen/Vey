#!/bin/bash
# SPDX-License-Identifier: MIT
# Exercise the actual text recognizer. No browser, web view, scripts or model is started.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
w=$(mktemp -d "${TMPDIR:-/tmp}/vey-canvas.XXXXXXXX")
trap 'rm -rf -- "$w"' EXIT
python3 -IB - "$w/Source.swift" <<'PY'
from pathlib import Path
import sys
source=Path('platforms/apple/UI/CanvasPage.swift').read_text()
start=source.index('enum CanvasHTML {')
if 'WebKit' in source[start:] or 'WKWebView' in source[start:]:
    raise RuntimeError("Scanner must be independent of web views")
Path(sys.argv[1]).write_text('import Foundation\n'+source[start:])
PY
xcrun swiftc -swift-version 5 -O -warnings-as-errors "$w/Source.swift" tests/apple-canvas/main.swift -o "$w/check"
"$w/check"
if [[ "${1:-}" = --measure ]]; then
    xcrun swiftc -swift-version 5 -parse-as-library -warnings-as-errors -O "$w/Source.swift" \
        tests/apple-canvas/Benchmark.swift -o "$w/measure"
    "$w/measure" 1048480
fi

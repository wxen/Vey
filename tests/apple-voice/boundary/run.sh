#!/bin/bash
# SPDX-License-Identifier: MIT
# Compile production voice sources with isolated synthetic input and transport.
set -euo pipefail
umask 077
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
target="${1:-macos}"
runs="${2:-1}"
if [[ "$target" != macos && "$target" != ios ]] || ! [[ "$runs" =~ ^[1-9][0-9]*$ ]]; then
    echo 'Usage: bash run.sh [macos|ios] [positive repeat count]' >&2
    exit 2
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-voice-boundary.XXXXXXXX")"
cleanup() {
    /usr/bin/python3 -IB - "$work" <<'PY'
from pathlib import Path
import shutil
import sys

p = Path(sys.argv[1])
if p.name.startswith("vey-voice-boundary.") and p.is_dir() and not p.is_symlink():
    shutil.rmtree(p)
PY
}
trap cleanup EXIT
mkdir -p "$work/modules" "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work"
export CLANG_MODULE_CACHE_PATH="$work/modules" SWIFT_MODULE_CACHE_PATH="$work/modules"
includes=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include
          -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include)
sources=(platforms/apple/Network/Wire.swift platforms/apple/Agent/{Native,ChatTransport}.swift
         platforms/apple/UI/AppAccent.swift platforms/apple/Settings/Services.swift platforms/apple/Localization/Language.swift
         vendor/app-ui-sdk/Sources/AppUI/{Theme,Surfaces,ReplyMarkdown,ReplyReading}.swift
         platforms/apple/Media/*.swift platforms/apple/Voice/*.swift "$here/Host.swift")
swift=(-parse-as-library -swift-version 5 -strict-concurrency=complete -warnings-as-errors
       -module-cache-path "$work/modules" -import-objc-header platforms/apple/VeyBridge.h "${includes[@]}")
if [[ "$target" == ios ]]; then
    xcrun --sdk iphoneos swiftc -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
        -target arm64-apple-ios17.0 "${swift[@]}" -typecheck "${sources[@]}"
    xcrun --sdk iphoneos swiftc -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
        -target arm64-apple-ios17.0 "${swift[@]}" -typecheck "${sources[@]}" "$here/Checks.swift"
    echo 'PASS iOS device SDK type checks, production and test bindings'
    exit 0
fi
# Check the original audio and network bindings before adding the test-only aliases.
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" "${swift[@]}" -typecheck "${sources[@]}"
for file in vendor/{ai-providers-sdk/src/ai_providers,agents-sdk/src/agents,mcp-tools-sdk/src/tools}.cpp; do
    xcrun clang++ -std=c++17 -mmacosx-version-min=14.0 "${includes[@]}" -c "$file" \
        -o "$work/$(basename "$file").o"
done
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" "${swift[@]}" "${sources[@]}" "$here/Checks.swift" \
    "$work"/*.o -lc++ -o "$work/check"
for ((i = 0; i < runs; i++)); do
    /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' "$work/check"
done

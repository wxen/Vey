#!/bin/bash
# SPDX-License-Identifier: MIT
# Apple playback and recognition are type-checked, then replaced for execution.
set -euo pipefail
umask 077
ulimit -c 0
cd "$(dirname "$0")/../../.."
sdk="${1:-macosx}"
if [[ "$sdk" != macosx && "$sdk" != iphoneos ]]; then
    echo 'Usage: bash tests/apple-voice/replay/run.sh [macosx|iphoneos]' >&2
    exit 2
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-replay.XXXXXXXX")"
cleanup() {
    /usr/bin/python3 -IB - "$work" <<'PY'
from pathlib import Path
from shutil import rmtree
import sys

root = Path(sys.argv[1])
if root.name.startswith('vey-replay.') and root.is_dir() and not root.is_symlink():
    rmtree(root)
PY
}
trap cleanup EXIT
mkdir "$work"/{home,modules}
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work"
export CLANG_MODULE_CACHE_PATH="$work/modules" SWIFT_MODULE_CACHE_PATH="$work/modules"
inc=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include
     -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include)
sources=(platforms/apple/Network/Wire.swift platforms/apple/Agent/{Native,ChatTransport}.swift
         platforms/apple/UI/{AppAccent,RecordingHistory,RecordedSpeech}.swift
         platforms/apple/Settings/Services.swift platforms/apple/Localization/Language.swift
         vendor/app-ui-sdk/Sources/AppUI/{Theme,Surfaces,ReplyMarkdown,ReplyReading}.swift
         platforms/apple/Media/*.swift platforms/apple/Voice/*.swift
         tests/apple-voice/boundary/Host.swift tests/apple-voice/replay/Clipboard.swift)
target="$(uname -m)-apple-macosx14.0"
if [[ "$sdk" == iphoneos ]]; then target=arm64-apple-ios17.0; fi
swift=(xcrun --sdk "$sdk" swiftc -target "$target" -sdk "$(xcrun --sdk "$sdk" --show-sdk-path)"
       -parse-as-library -swift-version 5 -strict-concurrency=complete -warnings-as-errors
       -module-cache-path "$work/modules" -import-objc-header platforms/apple/VeyBridge.h "${inc[@]}")
"${swift[@]}" -typecheck "${sources[@]}"
sources+=(tests/apple-voice/replay/Checks.swift)
if [[ "$sdk" == iphoneos ]]; then
    "${swift[@]}" -typecheck "${sources[@]}"
    echo 'PASS iOS replay production and test bindings'
    exit 0
fi
for file in vendor/{ai-providers-sdk/src/ai_providers,agents-sdk/src/agents,mcp-tools-sdk/src/tools}.cpp; do
    xcrun clang++ -std=c++17 -mmacosx-version-min=14.0 "${inc[@]}" -c "$file" -o "$work/$(basename "$file").o"
done
"${swift[@]}" "${sources[@]}" "$work"/*.o -lc++ -o "$work/check"
/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' "$work/check" "$work"

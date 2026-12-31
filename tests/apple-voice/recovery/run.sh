#!/bin/bash
# SPDX-License-Identifier: MIT
# Isolated dictation and recording recovery. No app launch, device or network.
set -euo pipefail
umask 077
ulimit -c 0
cd "$(dirname "$0")/../../.."
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --sdks ) ]]; then
    echo 'Usage: tests/apple-voice/recovery/run.sh [--sdks]' >&2
    exit 2
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/vey-recovery.XXXXXXXX")"
cleanup() {
    /usr/bin/python3 -IB - "$work" <<'PY'
from pathlib import Path
from shutil import rmtree
import sys

root = Path(sys.argv[1])
if root.name.startswith("vey-recovery.") and root.is_dir() and not root.is_symlink():
    rmtree(root)
PY
}
trap cleanup EXIT
mkdir "$work"/{home,modules,recordings}
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work"
export CLANG_MODULE_CACHE_PATH="$work/modules" SWIFT_MODULE_CACHE_PATH="$work/modules"
inc=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include
     -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include)
sources=(platforms/apple/Network/Wire.swift platforms/apple/Agent/Native.swift
         platforms/apple/UI/{DictationHUD,DictationSettings,RecordingHistory,RecordedSpeech}.swift
         platforms/apple/Settings/Services.swift platforms/apple/Localization/Language.swift
         vendor/app-ui-sdk/Sources/AppUI/{Theme,ReplyMarkdown,ReplyReading}.swift platforms/apple/Media/*.swift
         platforms/apple/Voice/{Dictation,DictationTake,RecordingLibrary,AppleSpeech,FluxSpeech,NovaSpeech,VoiceReader}.swift
         tests/apple-voice/boundary/Host.swift tests/apple-voice/replay/Clipboard.swift
         tests/apple-voice/recovery/*.swift)
flags=(-parse-as-library -swift-version 5 -strict-concurrency=complete -warnings-as-errors
       -module-cache-path "$work/modules" -import-objc-header platforms/apple/VeyBridge.h "${inc[@]}")
for file in vendor/{ai-providers-sdk/src/ai_providers,agents-sdk/src/agents,mcp-tools-sdk/src/tools}.cpp; do
    xcrun clang++ -std=c++17 -mmacosx-version-min=14.0 "${inc[@]}" -c "$file" -o "$work/$(basename "$file").o"
done
xcrun --sdk macosx swiftc -target "$(uname -m)-apple-macosx14.0" "${flags[@]}" "${sources[@]}" \
    "$work"/*.o -lc++ -o "$work/checks"
/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' "$work/checks" "$work/recordings"

if [[ ${1:-} == --sdks ]]; then
    xcrun --sdk iphoneos swiftc -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
        -target arm64-apple-ios17.0 "${flags[@]}" -typecheck "${sources[@]}"
    echo 'PASS iOS 17 SDK type check for dictation recovery'
fi

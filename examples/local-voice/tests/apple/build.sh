#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
umask 077
here="$(cd "$(dirname "$0")" && pwd -P)"
repo="$here"
while [[ ! -f "$repo/platforms/apple/VeyBridge.h" ]]; do
    [[ "$repo" != / ]] || { echo "Run inside a Vey checkout" >&2; exit 2; }
    repo="$(dirname "$repo")"
done
cd "$repo"
scratch="${1:?expected a private build directory}"
[[ -d "$scratch" && "$scratch" = /* ]] || exit 2
mkdir -p "$scratch/tmp" "$scratch/modules"
export TMPDIR="$scratch/tmp" CLANG_MODULE_CACHE_PATH="$scratch/modules" SWIFT_MODULE_CACHE_PATH="$scratch/modules"
includes=(-Icore/include -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include)
wire=platforms/apple/Network/Wire.swift
case "${3:-live}" in
    live)
        entry="$here/Interop.swift"
        media=(platforms/apple/Media/{LiveCall,LiveAudio}.swift)
        ;;
    dictation)
        wire="$scratch/DictationWire.swift"
        cat platforms/apple/Network/Wire.swift "$here/DictationTrust.swift" > "$wire"
        entry="$here/DictationChecks.swift"
        media=(platforms/apple/Media/MediaEngine.swift)
        ;;
    *) exit 2 ;;
esac
files=("$wire" platforms/apple/Agent/Native.swift platforms/apple/Media/{LiveSocket,MediaBytes}.swift "${media[@]}" "$here/SessionOnly.swift" "$entry")
flags=(-parse-as-library -swift-version 5 -module-cache-path "$scratch/modules" "${includes[@]}" -import-objc-header platforms/apple/VeyBridge.h)
case "${2:-macos}" in
    ios)
        xcrun --sdk iphonesimulator swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target arm64-apple-ios17.0-simulator "${flags[@]}" -typecheck "${files[@]}"
        xcrun --sdk iphoneos swiftc -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios17.0 "${flags[@]}" -typecheck "${files[@]}"
        ;;
    macos)
        objects=()
        for source in vendor/ai-providers-sdk/src/ai_providers.cpp vendor/agents-sdk/src/agents.cpp vendor/mcp-tools-sdk/src/tools.cpp; do
            object="$scratch/$(basename "$source").o"
            xcrun clang++ -mmacosx-version-min=14.0 -std=c++17 -Ivendor "${includes[@]}" -c "$source" -o "$object"
            objects+=("$object")
        done
        xcrun swiftc -target "$(uname -m)-apple-macosx14.0" "${flags[@]}" "${files[@]}" "${objects[@]}" -lc++ -o "$scratch/interop"
        ;;
    *) exit 2 ;;
esac

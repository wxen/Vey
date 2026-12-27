#!/bin/bash
# Offline regression checks for the Apple media bridge. Never opens a socket or a microphone.
set -euo pipefail
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/vey-media.XXXXXXXX")
cleanup() {
    local generated
    for generated in "$scratch"/*.o "$scratch"/checks "$scratch"/receipts "$scratch"/inbox.sqlite*; do
        if [[ -f "$generated" ]]; then unlink "$generated"; fi
    done
    rmdir "$scratch"
}
trap cleanup EXIT
incs=(-Icore/include -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include)
for source in vendor/ai-providers-sdk/src/ai_providers.cpp vendor/agents-sdk/src/agents.cpp vendor/mcp-tools-sdk/src/tools.cpp; do
    xcrun clang++ -mmacosx-version-min=14.0 -std=c++17 -Ivendor "${incs[@]}" -c "$source" -o "$scratch/$(basename "$source").o"
done
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -parse-as-library -swift-version 5 "${incs[@]}" -import-objc-header platforms/apple/VeyBridge.h \
    platforms/apple/Network/Wire.swift platforms/apple/Agent/Native.swift platforms/apple/Media/*.swift \
    tests/apple-media/Checks.swift "$scratch"/*.o -lc++ -o "$scratch/checks"
"$scratch/checks"
# Compile the deterministic socket separately so the main suite keeps Foundation's real types.
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -parse-as-library -swift-version 5 "${incs[@]}" -import-objc-header platforms/apple/VeyBridge.h \
    platforms/apple/Network/Wire.swift platforms/apple/Agent/Native.swift platforms/apple/Media/LiveSocket.swift \
    tests/apple-media/close/Checks.swift "$scratch"/*.o -lc++ -o "$scratch/receipts"
"$scratch/receipts"

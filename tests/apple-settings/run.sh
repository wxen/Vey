#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
umask 077
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/im-gateway-sdk/include)
for source in vendor/agents-sdk/src/agents.cpp vendor/ai-providers-sdk/src/ai_providers.cpp vendor/mcp-tools-sdk/src/tools.cpp; do
    xcrun clang++ -std=c++17 -mmacosx-version-min=14.0 "${flags[@]}" -c "$source" -o "$tmp/$(basename "$source").o"
done
xcrun swiftc -parse-as-library -D VEY_INTERNAL -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
    -import-objc-header platforms/apple/VeyBridge.h "${flags[@]}" \
    vendor/app-ui-sdk/Sources/AppUI/Theme.swift platforms/apple/Network/Wire.swift platforms/apple/Agent/Native.swift platforms/apple/Localization/Language.swift \
    platforms/apple/Settings/{Services,InternalImport}.swift tests/apple-settings/*.swift "$tmp"/*.o -lc++ -o "$tmp/test"
"$tmp/test" "$tmp"

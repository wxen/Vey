#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
node tests/apple-host/Fixture.mjs "$work/fixtures.json"
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/im-gateway-sdk/include)
for source in core/src/Store.cpp core/src/Catalog.cpp vendor/agents-sdk/src/agents.cpp vendor/ai-providers-sdk/src/ai_providers.cpp vendor/mcp-tools-sdk/src/tools.cpp;do
    xcrun clang++ -std=c++17 -O1 -g0 -mmacosx-version-min=14.0 "${flags[@]}" -c "$source" -o "$work/$(basename "$source").o"
done
xcrun swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -import-objc-header platforms/apple/VeyBridge.h "${flags[@]}" \
   vendor/app-ui-sdk/Sources/AppUI/Theme.swift platforms/apple/{Agent,Storage,Network,Localization}/*.swift \
   platforms/apple/Integrations/Connectors.swift platforms/apple/Settings/Services.swift \
   platforms/apple/Media/{MediaEngine,MediaBytes}.swift "$work"/*.o -lc++ -lsqlite3 tests/apple-host/*.swift -o "$work/test"
"$work/test" "$work/fixtures.json"

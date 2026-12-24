#!/bin/bash
# Test-only inputs. No application profiles, real keys or network access.
set -euo pipefail
cd "$(dirname "$0")/../.."
umask 077
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
incs=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include)
mac="$(uname -m)-apple-macosx14.0"
for file in core/src/Store.cpp core/src/Catalog.cpp vendor/agents-sdk/src/agents.cpp vendor/mcp-tools-sdk/src/tools.cpp vendor/ai-providers-sdk/src/ai_providers.cpp; do
    xcrun clang++ -target "$mac" -std=c++17 -g0 -O0 "${incs[@]}" -c "$file" -o "$dir/$(basename "$file").o"
done
xcrun swiftc -parse-as-library -target "$mac" -swift-version 5 "${incs[@]}" -import-objc-header platforms/apple/VeyBridge.h \
    vendor/app-ui-sdk/Sources/AppUI/Theme.swift platforms/apple/{Agent,Storage,Network,Localization}/*.swift \
    platforms/apple/Integrations/Connectors.swift platforms/apple/Settings/Services.swift \
    platforms/apple/Media/{MediaEngine,MediaBytes}.swift platforms/apple/Files/TransferMarker.swift platforms/apple/Transfer/{PortablePacket,PortableStore,PortableFile}.swift \
    "$dir"/*.o -lc++ -lsqlite3 tests/apple-transfer/Checks.swift -o "$dir/checks"
"$dir/checks" "$dir"
xcrun swiftc -parse-as-library -swift-version 5 -strict-concurrency=complete -warnings-as-errors -target "$mac" \
    platforms/apple/Files/TransferMarker.swift platforms/apple/Transfer/PortablePacket.swift tests/apple-transfer/Bridge.swift -o "$dir/bridge"
python3 tests/apple-transfer/interop.py "${VEY_WEB_FIXTURE:-platforms/shared/tests/transfer-interop.mjs}" "$dir/bridge"

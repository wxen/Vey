#!/bin/bash
# Exercise the actual Swift/C++ adapter with disposable storage and an in-memory transport.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/vey-messaging.XXXXXXXX")
cleanup() {
    local generated
    for generated in "$work"/*.o "$work"/checks "$work"/inbox.sqlite*; do
        if [[ -f "$generated" ]]; then unlink "$generated"; fi
    done
    rmdir "$work"
}
trap cleanup EXIT
incs=(-Icore/include -Ivendor -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include \
      -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include)
for source in vendor/ai-providers-sdk/src/ai_providers.cpp vendor/agents-sdk/src/agents.cpp \
              vendor/mcp-tools-sdk/src/tools.cpp vendor/im-gateway-sdk/src/im_gateway.cpp; do
    xcrun clang++ -mmacosx-version-min=14.0 -std=c++17 "${incs[@]}" -c "$source" -o "$work/$(basename "$source").o"
done
xcrun swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
    -warnings-as-errors -strict-concurrency=complete "${incs[@]}" -import-objc-header platforms/apple/VeyBridge.h \
    platforms/apple/Network/Wire.swift platforms/apple/Agent/Native.swift platforms/apple/Integrations/MessageDelivery.swift \
    tests/apple-messaging/Checks.swift "$work"/*.o -lc++ -lsqlite3 -o "$work/checks"
"$work/checks" "$work"

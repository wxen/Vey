#!/bin/bash
# SPDX-License-Identifier: MIT
# In-memory model and HTTP responses. No hardware, accounts or external I/O.
set -euo pipefail
umask 077
ulimit -c 0
cd "$(dirname "$0")/../.."
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-page-budget.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/"
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/ai-providers-sdk/include
       -Ivendor/mcp-tools-sdk/include -Ivendor/im-gateway-sdk/include)
for file in core/src/{Store,Catalog}.cpp vendor/{agents-sdk/src/agents,ai-providers-sdk/src/ai_providers,mcp-tools-sdk/src/tools}.cpp; do
    xcrun clang++ -std=c++17 -O1 -g0 -mmacosx-version-min=14.0 "${flags[@]}" -c "$file" -o "$work/$(basename "$file").o"
done
xcrun swiftc -j 1 -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
    -whole-module-optimization -module-cache-path "$work/modules" -import-objc-header platforms/apple/VeyBridge.h "${flags[@]}" \
    vendor/app-ui-sdk/Sources/AppUI/Theme.swift platforms/apple/{Agent,Network,Localization}/*.swift \
    platforms/apple/Storage/{Store,Models}.swift platforms/apple/Integrations/Connectors.swift \
    platforms/apple/Settings/Services.swift platforms/apple/Media/{MediaEngine,MediaBytes}.swift \
    platforms/apple/Files/TransferMarker.swift platforms/apple/Transfer/PortablePacket.swift \
    tests/apple-transport/Defaults.swift tests/apple-page-budget/Checks.swift "$work"/*.o -lc++ -lsqlite3 -o "$work/checks"
"$work/checks" "$work/fixture.sqlite"

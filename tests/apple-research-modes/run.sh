#!/bin/bash
# SPDX-License-Identifier: MIT
# Run serialized research requests against an in-memory responder.
set -euo pipefail
umask 077
ulimit -c 0
cd "$(dirname "$0")/../.."
fixture=tests/apple-research-modes
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-research.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
export TMPDIR="$work/" HOME="$work/home" CFFIXED_USER_HOME="$work/home"
mkdir -p "$HOME"
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/im-gateway-sdk/include)
for source in core/src/Store.cpp core/src/Catalog.cpp vendor/agents-sdk/src/agents.cpp vendor/ai-providers-sdk/src/ai_providers.cpp vendor/mcp-tools-sdk/src/tools.cpp; do
    xcrun clang++ -std=c++17 -O1 -g0 -mmacosx-version-min=14.0 "${flags[@]}" -c "$source" -o "$work/$(basename "$source").o"
done
python3 -IB "$fixture/session_fixture.py" "$work/SessionFixture.swift"
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
    -whole-module-optimization -module-cache-path "$work/modules" -import-objc-header platforms/apple/VeyBridge.h "${flags[@]}" \
    vendor/app-ui-sdk/Sources/AppUI/Theme.swift platforms/apple/{Agent,Network,Localization}/*.swift \
    platforms/apple/Storage/{Store,Models}.swift platforms/apple/Integrations/Connectors.swift platforms/apple/Settings/Services.swift \
    platforms/apple/Media/{MediaEngine,MediaBytes}.swift platforms/apple/Files/TransferMarker.swift platforms/apple/Transfer/PortablePacket.swift \
    platforms/apple/App/Disclosure.swift platforms/apple/UI/ResearchView.swift \
    "$work"/*.o -lc++ -lsqlite3 "$fixture/Integration.swift" "$fixture/AutomaticMemory.swift" "$fixture/Receipts.swift" "$fixture/Quota.swift" "$fixture/Sustained.swift" "$fixture/Library.swift" "$fixture/Review.swift" "$fixture/WebChecks.swift" "$fixture/ContextChecks.swift" "$work/SessionFixture.swift" -o "$work/integration"
cp platforms/apple/Localization/Language.tsv "$work/"
"$work/integration" "$work/synthetic.sqlite"

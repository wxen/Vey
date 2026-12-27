#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
umask 077
if [[ "${2:-}" != --live-public-links || $# != 2 ]]; then
    echo "Supply a new directory and --live-public-links to allow the two public requests."
    exit 2
fi
cd "$(dirname "$0")/../.."
out="${1:?New output directory}"
mkdir "$out"
out="$(cd "$out" && pwd)"
work="$(mktemp -d "$out/compile.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
# macOS can reuse a command-line executable's preference domain across
# disposable home directories. Never read or reset another run's counters.
probe="$work/VeyWebProbe_${work##*.}"
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/im-gateway-sdk/include)
for source in core/src/Store.cpp core/src/Catalog.cpp vendor/agents-sdk/src/agents.cpp vendor/ai-providers-sdk/src/ai_providers.cpp vendor/mcp-tools-sdk/src/tools.cpp;do
    xcrun clang++ -std=c++17 -O1 -g0 -mmacosx-version-min=14.0 "${flags[@]}" -c "$source" -o "$work/$(basename "$source").o"
done
xcrun swiftc -j 1 -whole-module-optimization -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
   -import-objc-header platforms/apple/VeyBridge.h "${flags[@]}" vendor/app-ui-sdk/Sources/AppUI/Theme.swift \
   platforms/apple/{Agent,Network,Localization}/*.swift platforms/apple/Storage/{Store,Models}.swift \
   platforms/apple/Integrations/Connectors.swift platforms/apple/Settings/Services.swift \
   platforms/apple/Media/{MediaEngine,MediaBytes}.swift "$work"/*.o -lc++ -lsqlite3 \
   platforms/apple/Files/TransferMarker.swift platforms/apple/Transfer/PortablePacket.swift \
   tests/apple-built-in-web/Probe.swift -o "$probe"
mkdir "$work/profile"
HOME="$work/profile" CFFIXED_USER_HOME="$work/profile" TMPDIR="$work/profile" "$probe" "$out"

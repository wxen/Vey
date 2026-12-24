#!/bin/bash
# SPDX-License-Identifier: MIT
# Run on macOS with Xcode. Arguments are the source checkout and a new output path.
set -euo pipefail
ulimit -c 0
umask 077
src=$(cd "$(dirname "$0")" && pwd)
root=$(cd "${1:?Path to the Vey source tree}" && pwd)
mkdir "${2:?New build directory}"
out=$(cd "$2" && pwd)
tmp=$(mktemp -d "$out/compile.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
cd "$root"
shasum -a 256 -c "$src/inputs.sha256" >/dev/null
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/im-gateway-sdk/include)
for unit in core/src/Store.cpp core/src/Catalog.cpp vendor/agents-sdk/src/agents.cpp vendor/ai-providers-sdk/src/ai_providers.cpp vendor/mcp-tools-sdk/src/tools.cpp; do
    xcrun clang++ -std=c++17 -O1 -g0 -mmacosx-version-min=14.0 "${flags[@]}" -c "$unit" -o "$tmp/$(basename "$unit").o"
done
python3 -IB - "$tmp" <<'PY'
from pathlib import Path
import sys
s=Path('platforms/apple/Agent/Tools.swift').read_text()
test='|| (name == "document_find" && !documents.isEmpty)'
if s.count(test)!=1:
    raise ValueError("Unexpected tool list filter")
Path(sys.argv[1], "Tools.swift").write_text(s.replace(test, test + ' || name == "image_generate" || name == "video_generate"'))
PY
for arm in A F; do
    agent=()
    for item in platforms/apple/Agent/*.swift; do
        if [[ "$arm" = F && "$item" = platforms/apple/Agent/Tools.swift ]]; then
            item="$tmp/Tools.swift"
        fi
        agent+=("$item")
    done
    xcrun swiftc -j 1 -whole-module-optimization -parse-as-library -swift-version 5 \
        -target "$(uname -m)-apple-macosx14.0" -import-objc-header platforms/apple/VeyBridge.h \
        "${flags[@]}" vendor/app-ui-sdk/Sources/AppUI/Theme.swift \
        "${agent[@]}" platforms/apple/{Network,Localization}/*.swift platforms/apple/Storage/{Store,Models}.swift \
        platforms/apple/Integrations/Connectors.swift platforms/apple/Settings/Services.swift \
        platforms/apple/Media/{MediaEngine,MediaBytes}.swift "$tmp"/*.o -lc++ -lsqlite3 \
        "$src/Route.swift" -o "$out/host-$arm"
done

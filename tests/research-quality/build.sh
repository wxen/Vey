#!/bin/bash
# Compile the captured Vey 1.0.2 host against a separately exported source tree.
# No requests are made, and the build does not read provider configuration.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
if [[ "$#" -ne 2 ]]; then echo "Usage: build.sh SOURCE_ROOT NEW_BUILD_DIR" >&2; exit 2; fi
src="$(cd "$1" && pwd)"
mkdir "$2"
build="$(cd "$2" && pwd)"
cd "$src"
python3 - "$here/sources.json" <<'PY'
from pathlib import Path
from hashlib import sha256
import json,sys
manifest=json.loads(Path(sys.argv[1]).read_text())
for filename,digest in manifest['sha256'].items():
    if sha256(Path(filename).read_bytes()).hexdigest()!=digest:
        raise SystemExit('Source differs from the pinned Vey snapshot: '+filename)
PY
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/im-gateway-sdk/include)
for unit in core/src/Store.cpp vendor/agents-sdk/src/agents.cpp vendor/ai-providers-sdk/src/ai_providers.cpp vendor/mcp-tools-sdk/src/tools.cpp; do
  xcrun clang++ -std=c++17 -O1 -g0 -mmacosx-version-min=14.0 "${flags[@]}" -c "$unit" -o "$build/$(basename "$unit").o"
done
xcrun swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
  -import-objc-header platforms/apple/VeyBridge.h "${flags[@]}" \
  vendor/app-ui-sdk/Sources/AppUI/Theme.swift platforms/apple/Agent/*.swift \
  platforms/apple/Storage/{Models,Store}.swift platforms/apple/Settings/Services.swift \
  platforms/apple/Integrations/Connectors.swift "$here/Host.swift" \
  "$build"/*.o -lc++ -lsqlite3 -o "$build/host"

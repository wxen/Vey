#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
out="${1:?New output directory}"
mkdir "$out"
out="$(cd "$out" && pwd)"
work="$(mktemp -d "$out/compile.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/im-gateway-sdk/include)
for source in core/src/Store.cpp core/src/Catalog.cpp vendor/agents-sdk/src/agents.cpp vendor/ai-providers-sdk/src/ai_providers.cpp vendor/mcp-tools-sdk/src/tools.cpp;do
    xcrun clang++ -std=c++17 -O1 -g0 -mmacosx-version-min=14.0 "${flags[@]}" -c "$source" -o "$work/$(basename "$source").o"
done
xcrun swiftc -j 1 -whole-module-optimization -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
   -import-objc-header platforms/apple/VeyBridge.h "${flags[@]}" vendor/app-ui-sdk/Sources/AppUI/Theme.swift \
   platforms/apple/{Agent,Network,Localization}/*.swift platforms/apple/Storage/{Store,Models}.swift \
   platforms/apple/Integrations/Connectors.swift platforms/apple/Settings/Services.swift \
   platforms/apple/Media/{MediaEngine,MediaBytes}.swift "$work"/*.o -lc++ -lsqlite3 \
   tests/context-benefit/Project.swift -o "$work/test"
HOME="$work" CFFIXED_USER_HOME="$work" /usr/bin/sandbox-exec -p '(version 1) (allow default) (deny network*)' \
   "$work/test" "$PWD/tests/context-benefit/design/cases.json" "$out"

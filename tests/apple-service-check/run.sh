#!/bin/bash
# SPDX-License-Identifier: MIT
# Offline host. Both model and listing transports resolve to in-memory functions.
set -euo pipefail
umask 077
ulimit -c 0
cd "$(dirname "$0")/../.."
suite=tests/apple-service-check
work=$(mktemp -d "${TMPDIR:-/tmp}/vey-service-check.XXXXXXXX")
trap 'find "$work" -type f -exec rm {} +; find "$work" -depth -type d -exec rmdir {} +' EXIT
mkdir "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/" CLANG_MODULE_CACHE_PATH="$work/modules"
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include)
target="$(uname -m)-apple-macosx14.0"
for file in core/src/Catalog.cpp vendor/{agents-sdk/src/agents,ai-providers-sdk/src/ai_providers,mcp-tools-sdk/src/tools}.cpp; do
    xcrun clang++ -std=c++17 -O0 -g0 -target "$target" "${flags[@]}" -c "$file" -o "$work/$(basename "$file").o"
done
xcrun swiftc -parse-as-library -swift-version 5 -target "$target" -whole-module-optimization \
    -module-cache-path "$work/modules" -import-objc-header platforms/apple/VeyBridge.h "${flags[@]}" \
    vendor/app-ui-sdk/Sources/AppUI/Theme.swift platforms/apple/Network/Wire.swift \
    platforms/apple/Agent/{Native,ChatTransport,ToolDiscovery}.swift platforms/apple/Storage/Models.swift \
    platforms/apple/Localization/Language.swift platforms/apple/Settings/Services.swift \
    platforms/apple/Integrations/Connectors.swift tests/apple-transport/Defaults.swift \
    "$suite/Checks.swift" "$work"/*.o -lc++ -o "$work/checks"
cp platforms/apple/Localization/Language.tsv "$work/"
"$work/checks"

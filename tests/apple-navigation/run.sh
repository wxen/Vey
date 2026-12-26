#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
umask 077
ulimit -c 0
cd "$(dirname "$0")/../.."
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-navigation.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/"
python3 -IB tests/apple-navigation/host.py "$work/Host.swift"
flags=(-Icore/include -Ivendor -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include
       -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include)
xcrun clang++ -std=c++17 -mmacosx-version-min=14.0 "${flags[@]}" -c core/src/Store.cpp -o "$work/Store.o"
xcrun swiftc -j 1 -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -parse-as-library \
    -warnings-as-errors -module-cache-path "$work/modules" "${flags[@]}" \
    -import-objc-header platforms/apple/VeyBridge.h \
    vendor/app-ui-sdk/Sources/AppUI/Theme.swift platforms/apple/Settings/Services.swift \
    platforms/apple/Storage/{Models,Store}.swift platforms/apple/Files/TransferMarker.swift \
    platforms/apple/Integrations/DraftIntake.swift "$work/Host.swift" tests/apple-navigation/Checks.swift \
    "$work/Store.o" -lc++ -lsqlite3 -o "$work/navigation"
"$work/navigation" "$work/navigation.sqlite"

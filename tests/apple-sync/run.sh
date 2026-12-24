#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
xcrun clang++ -mmacosx-version-min=14.0 -std=c++17 -Icore/include -Ivendor -O1 -c core/src/Store.cpp -o "$dir/Store.o"
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -parse-as-library -swift-version 5 -warnings-as-errors \
  -Icore/include -Ivendor -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include \
  -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include \
  -import-objc-header platforms/apple/VeyBridge.h platforms/apple/Sync/*.swift platforms/apple/UI/NotebookRows.swift \
  tests/apple-sync/*.swift \
  platforms/apple/Storage/Models.swift platforms/apple/Storage/Store.swift \
  platforms/apple/Settings/Services.swift vendor/app-ui-sdk/Sources/AppUI/Theme.swift \
  "$dir/Store.o" -lc++ -lsqlite3 -o "$dir/test"
"$dir/test" "$dir" "$@"

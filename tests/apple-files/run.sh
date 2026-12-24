#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
python3 tests/apple-files/fixtures.py "$work/fixtures"
xcrun clang++ -mmacosx-version-min=14.0 -std=c++17 -O1 -Ivendor -Ivendor/mcp-tools-sdk/include \
  -c vendor/mcp-tools-sdk/src/tools.cpp -o "$work/tools.o"
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -parse-as-library -swift-version 5 -strict-concurrency=complete \
  -warnings-as-errors -Icore/include -Ivendor -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include \
  -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include \
  -import-objc-header platforms/apple/VeyBridge.h \
  platforms/apple/Files/*.swift tests/apple-files/*.swift "$work/tools.o" \
  -lc++ -o "$work/read"
"$work/read" "$work/fixtures"

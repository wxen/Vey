#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
umask 077
ulimit -c 0
cd "$(dirname "$0")/../.."
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-selection.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/home" "$work/modules"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/"
# Isolate the production in-process JSON bridge from network and storage code.
sed '/^    struct InvalidArguments:/,$d' platforms/apple/Agent/Native.swift > "$work/Native.swift"
echo '}' >> "$work/Native.swift"
xcrun clang++ -O2 -std=c++17 -mmacosx-version-min=14.0 -Ivendor -Ivendor/mcp-tools-sdk/include \
    -c "${VEY_MCP_TOOLS_SOURCE:-vendor/mcp-tools-sdk/src/tools.cpp}" -o "$work/tools.o"
flags=(-parse-as-library -import-objc-header vendor/mcp-tools-sdk/include/vey/tools.h -swift-version 5 -strict-concurrency=complete -warnings-as-errors
       -module-cache-path "$work/modules" vendor/app-ui-sdk/Sources/AppUI/{ReplyMarkdown,ReplyReading}.swift
       "$work/Native.swift" tests/apple-selection/Host.swift platforms/apple/UI/MessageSelection.swift
       platforms/apple/UI/AttachmentReviewSheet.swift tests/apple-selection/Checks.swift)
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" "${flags[@]}" "$work/tools.o" -lc++ -o "$work/check"
/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' "$work/check" "$@"
xcrun --sdk iphoneos swiftc -target arm64-apple-ios17.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
    -typecheck "${flags[@]}"
echo 'PASS iOS 17 native selection type check'

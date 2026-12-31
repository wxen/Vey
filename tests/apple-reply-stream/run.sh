#!/bin/bash
# SPDX-License-Identifier: MIT
# Compile the real display buffer without launching the app or contacting a provider.
set -euo pipefail
umask 077
ulimit -c 0
cd "$(dirname "$0")/../.."
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-stream.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir "$work"/{home,modules}
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work"
{
    echo 'import Foundation'
    echo 'import Observation'
    sed -n '/^enum ReplyVisibility {/,/^}/p' platforms/apple/Agent/ChatTransport.swift
    echo '@MainActor @Observable'
    sed -n '/^final class ReplyStream {/,/^}/p' platforms/apple/App/Session.swift
} > "$work/Stream.swift"
flags=(-parse-as-library -swift-version 5 -strict-concurrency=complete -warnings-as-errors
       -module-cache-path "$work/modules" "$work/Stream.swift" tests/apple-reply-stream/Checks.swift)
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" "${flags[@]}" -o "$work/check"
/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' "$work/check"
xcrun --sdk iphoneos swiftc -target arm64-apple-ios17.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
    -typecheck "${flags[@]}"
echo "PASS iOS streaming buffer typecheck"

#!/bin/bash
# SPDX-License-Identifier: MIT
# Compile the same HUD and hold logic for both Apple targets. No app launch.
set -euo pipefail
umask 077
ulimit -c 0
cd "$(dirname "$0")/../../.."
scratch="$(mktemp -d "${TMPDIR:-/tmp}/vey-gesture.XXXXXXXX")"
cleanup() {
    if [[ -f "$scratch/check" ]]; then unlink "$scratch/check"; fi
    rmdir "$scratch"
}
trap cleanup EXIT
sources=(platforms/apple/UI/DictationHUD.swift tests/apple-voice/gesture/Checks.swift)
flags=(-parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors)
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" "${flags[@]}" "${sources[@]}" -o "$scratch/check"
/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' "$scratch/check"
xcrun --sdk iphoneos swiftc -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios17.0 \
    "${flags[@]}" -typecheck "${sources[@]}"
echo 'PASS iOS dictation gesture and status bindings'

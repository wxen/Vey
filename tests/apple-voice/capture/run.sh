#!/bin/bash
# Pure synthetic PCM. No device, permission request, playback or network.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../../.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/vey-capture.XXXXXXXX")
cleanup() {
    local generated
    for generated in "$scratch"/checks "$scratch"/*.wav "$scratch"/*.m4a; do
        if [[ -f "$generated" ]]; then unlink "$generated"; fi
    done
    rmdir "$scratch"
}
trap cleanup EXIT
sources=(platforms/apple/Voice/DictationTake.swift tests/apple-voice/capture/Checks.swift)
flags=(-parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors)
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" "${flags[@]}" "${sources[@]}" -o "$scratch/checks"
"$scratch/checks" "$scratch"
xcrun --sdk iphoneos swiftc -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios17.0 \
    "${flags[@]}" -typecheck "${sources[@]}"

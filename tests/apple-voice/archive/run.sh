#!/bin/bash
# Offline fixtures only. No device, microphone, playback or network access.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../../.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/vey-recordings.XXXXXXXX")
cleanup() {
    if [[ -f "$scratch/checks" ]]; then unlink "$scratch/checks"; fi
    rmdir "$scratch"
}
trap cleanup EXIT

flags=(-swift-version 5 -parse-as-library -strict-concurrency=complete -warnings-as-errors)
library=platforms/apple/Voice/RecordingLibrary.swift
xcrun --sdk macosx swiftc "${flags[@]}" -target "$(uname -m)-apple-macosx14.0" \
    "$library" tests/apple-voice/archive/Checks.swift -o "$scratch/checks"
"$scratch/checks" "$scratch"
if [[ ${1:-} == --sdks ]]; then
    xcrun --sdk macosx swiftc "${flags[@]}" -target "$(uname -m)-apple-macosx$(xcrun --sdk macosx --show-sdk-version)" \
        -typecheck "$library"
    for ios in 17.0 "$(xcrun --sdk iphoneos --show-sdk-version)"; do
        xcrun --sdk iphoneos swiftc "${flags[@]}" -target "arm64-apple-ios$ios" -typecheck "$library"
    done
fi

#!/bin/bash
# SPDX-License-Identifier: MIT
# Link the actual model lab against in-memory providers. No app launch or network.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-effort.XXXXXXXX")"
cleanup() {
    /usr/bin/python3 -IB - "$work" <<'PY'
from pathlib import Path
import shutil
import sys

folder = Path(sys.argv[1])
if folder.name.startswith("vey-effort.") and folder.is_dir() and not folder.is_symlink():
    shutil.rmtree(folder)
PY
}
trap cleanup EXIT
report_phase() {
    if [[ "${VEY_EFFORT_PROGRESS:-}" == 1 ]]; then
        printf 'Apple effort fixture · %s\n' "$1" >&2
    fi
}
mkdir -p "$work/modules" "$work/home"
export TMPDIR="$work" HOME="$work/home" CFFIXED_USER_HOME="$work/home"
export CLANG_MODULE_CACHE_PATH="$work/modules" SWIFT_MODULE_CACHE_PATH="$work/modules"
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/ai-providers-sdk/include
       -Ivendor/mcp-tools-sdk/include -Ivendor/im-gateway-sdk/include)
swift=(-parse-as-library -swift-version 5 -module-cache-path "$work/modules"
       -import-objc-header platforms/apple/VeyBridge.h "${flags[@]}"
       vendor/app-ui-sdk/Sources/AppUI/{Theme,Surfaces}.swift
       platforms/apple/Agent/{Native,ChatTransport}.swift platforms/apple/Network/Wire.swift
       platforms/apple/UI/AppAccent.swift platforms/apple/Settings/{Services,Compare}.swift platforms/apple/Localization/Language.swift
       tests/apple-effort/{Host,Checks}.swift)
case "${1:-macos}" in
    ios|simulator)
        sdk=iphoneos
        target=arm64-apple-ios17.0
        if [[ "$1" == simulator ]]; then
            sdk=iphonesimulator
            target="$target-simulator"
        fi
        xcrun --sdk "$sdk" swiftc -sdk "$(xcrun --sdk "$sdk" --show-sdk-path)" -target "$target" \
            -typecheck "${swift[@]}"
        ;;
    macos)
        for source in vendor/{agents-sdk/src/agents,ai-providers-sdk/src/ai_providers,mcp-tools-sdk/src/tools}.cpp; do
            report_phase "Compile $(basename "$source")"
            xcrun clang++ -std=c++17 -mmacosx-version-min=14.0 "${flags[@]}" -c "$source" \
                -o "$work/$(basename "$source").o"
        done
        cp platforms/apple/Localization/Language.tsv "$work/"
        report_phase 'Compile Swift model lab'
        xcrun swiftc -target "$(uname -m)-apple-macosx14.0" "${swift[@]}" "$work"/*.o -lc++ -o "$work/checks"
        report_phase 'Run the local request matrix'
        "$work/checks"
        report_phase 'All contract checks finished'
        ;;
    *) exit 2 ;;
esac

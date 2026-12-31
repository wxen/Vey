#!/bin/bash
# SPDX-License-Identifier: MIT
# A hidden SwiftUI export page. No Vey profile, network, clipboard or system picker.
set -euo pipefail
umask 077
ulimit -c 0
cd "$(dirname "$0")/../.."
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-export.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
mkdir "$work"/{home,modules}
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work"
export CLANG_MODULE_CACHE_PATH="$work/modules" SWIFT_MODULE_CACHE_PATH="$work/modules"
{
    sed -n '1,/^struct InitialNote:/p' platforms/apple/Storage/Models.swift | sed '$d'
    sed -n '/^extension Message {/,/^}/p' platforms/apple/App/Organization.swift
    echo 'extension Session {'
    sed -n '/^    struct ExportSource:/,/^    func saveService(/p' platforms/apple/App/Organization.swift | sed '$d'
    echo '}'
    echo 'import SwiftUI'
    echo 'import UniformTypeIdentifiers'
    echo '@MainActor @Observable'
    sed -n '/^final class ExportPreview {/,$p' platforms/apple/UI/Library.swift
    cat tests/apple-export/Host.swift
} > "$work/Client.swift"
flags=(-parse-as-library -swift-version 5 -strict-concurrency=complete -warnings-as-errors
       -module-cache-path "$work/modules" "$work/Client.swift" tests/apple-export/Checks.swift)
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" "${flags[@]}" -o "$work/check"
/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' "$work/check"
xcrun --sdk iphoneos swiftc -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
    -target arm64-apple-ios17.0 -typecheck "${flags[@]}"
echo "PASS iOS export bindings"

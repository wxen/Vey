#!/bin/bash
# SPDX-License-Identifier: MIT
# Exercise the parsed text and its display attributes without starting the app.
set -euo pipefail
umask 077
ulimit -c 0
cd "$(dirname "$0")/../.."
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-markdown.XXXXXXXX")"
trap 'find "$work" -type f -exec rm {} +; find "$work" -depth -type d -exec rmdir {} +' EXIT
mkdir -p "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work" CLANG_MODULE_CACHE_PATH="$work/modules"
source=platforms/apple/UI/MessageCell.swift
cat > "$work/View.swift" <<'SWIFT'
import SwiftUI
struct Theme { let textSize = 17.0, lineGap = 5.0, radius = 18.0; let design = Font.Design.default; let replyEmphasis = ReplyEmphasis.standard }
struct Prefs { let theme = Theme() }
struct Buffer { func codeRemainder(after index: Int) -> String { "" } }
@MainActor @Observable final class Session { let prefs = Prefs(); let streamed = Buffer() }
enum Platform { static func copy(_ value: String) { preconditionFailure("No clipboard in tests") } }
func L(_ key: String) -> String { key }
SWIFT
sed -n '/^struct RichText: View {/,$p' "$source" >> "$work/View.swift"
sources=(vendor/app-ui-sdk/Sources/AppUI/{Theme,ReplyMarkdown,ReplyTypography,ReplyReading,ReplyTableIndex}.swift)
mac="$(uname -m)-apple-macosx14.0"
for target in "$mac" arm64-apple-ios17.0 arm64-apple-ios18.0 "arm64-apple-ios$(xcrun --sdk iphoneos --show-sdk-version)";do
    sdk=iphoneos
    [[ "$target" = "$mac" ]] && sdk=macosx
    xcrun swiftc -swift-version 5 -typecheck -target "$target" -sdk "$(xcrun --sdk "$sdk" --show-sdk-path)" \
        -module-cache-path "$work/modules" "${sources[@]}" "$work/View.swift" platforms/apple/UI/ReplyTableSheet.swift
    echo "Type-checked $target"
done
xcrun swiftc -swift-version 5 -O -parse-as-library -target "$mac" -module-cache-path "$work/modules" \
    "${sources[@]}" tests/apple-markdown/Checks.swift -o "$work/check"
"$work/check"
